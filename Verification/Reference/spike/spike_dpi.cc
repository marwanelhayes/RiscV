// =============================================================================
// spike_dpi.cc
// -----------------------------------------------------------------------------
// Spike (riscv-isa-sim) as a second, independent ISA reference for the
// full-core checker. commit_checker steps it once per commit next to the
// in-house ISS, with the same interrupt lines, the same DUT read value for
// mcycle and the same TB mtime, and compares the two commit records field by
// field.
//
// The hart is a bare processor_t on a simif_t that provides the core's
// shared RAM of 2^ADDR_BITS bytes at PA 0; an access outside it is an access
// fault, like the core.
//
// SoC map (spike_soc before spike_init; commit_checker at VIRT_MAP):
// DRAM at mem_base, the boot ROM (words from spike_rom_word, read-only), the
// device list (spike_device) and the reset PC. Devices are not modelled; the
// MMIO feed (spike_mmio, before each step) carries the DUT's uncached access:
//   - mmio_load in a device returns the DUT's value only for the address the
//     DUT read, else false (access fault); mmio_store to a device succeeds
//     (commit_checker compares the store record); holes and anything outside
//     DRAM/ROM/devices return false; mmio_fetch only from DRAM and ROM
//   - reservable() = DRAM only (Priv §3.6.3.2: I/O is RsrvNone)
//   - spec over Spike: Spike's AMO path (mmu.h amo: store_slow_path probe, then
//     load and store through mmio_*) would complete on a device whenever the
//     feed matched; an AMO (opcode 0x2F) on a device is refused in mmio_* so it
//     takes the store/AMO access fault (Priv §3.6.3.1: I/O is AMONone; on the
//     read-only ROM Spike's own store already faults)
//
// Core profile: the implementation choices the specs leave open, set the way
// the core documents them (riscv_iss_pkg.sv header). Everything else is
// Spike's own reading of the specs.
//   - ISA rv<XLEN>imaf_zicsr_zicntr_zifencei_sstc, M, S and U modes (priv "MSU"),
//     no mcountinhibit, WFI is a NOP (wfi_as_nop)
//   - Sv32 on RV32, Sv39 / Sv48 / Sv57 on RV64 (max_vaddr_bits 32 / 57),
//     ASID on both (ASIDLEN 9 / 16), Svade: A/D are never written. The
//     walker reads PTEs through mmio_load on the RAM below, PMP-checked as S;
//     with commit logging Spike caches no TLB entry, only PTEs (pte_cache),
//     which SFENCE.VMA, satp, privilege and MPP/MPRV/SUM/MXR changes flush
//   - 16 PMP entries, 4-byte granularity, entry 0 resets to NAPOT RWX; no Smepmp CSRs
//   - f0-f31 reset to +0 like x0-x31 (Spike's raw reset value is not a boxed
//     single and would read as NaN)
//   - scontext does not exist; medeleg bit 19 (Zicntr fault) is writable, as in Spike
//   - misa is read-only; mvendorid = the core's value, marchid = 0
//   - mtval/stval = 0 for illegal-instruction and breakpoint traps
//   - mstatus.FS is real (reset Off); only an FP register or fcsr write dirties it
//   - FP operations do not accrue fflags (known core gap)
//   - mcycle/cycle(h) reads return the DUT's value (not predictable)
//   - time/timeh read the TB's mtime: spike_step syncs it into Spike's time
//     CSR before every step, so Spike's own read path (mcounteren gate,
//     timeh) and Sstc (stimecmp, mip.STIP from the synced time) are used;
//     stimecmp resets to 0, menvcfg.STCE to 0 (Spike's values)
//   - data RAM is reservable (LR/SC work on it; Spike's default treats
//     MMIO-only memory as non-reservable and would raise access faults);
//     outside RAM nothing is reservable, so an SC there takes the store
//     access fault (mmu.h check_load_reservation)
// =============================================================================
#include <riscv/mmu.h>
#include <riscv/processor.h>
#include <riscv/simif.h>
#include <riscv/cfg.h>
#include <riscv/csrs.h>
#include <riscv/encoding.h>
#include <svdpi.h>

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace {

constexpr unsigned ADDR_BITS = 17;                    // 128 KiB per memory, as FINAL_ADDR_WIDTH

// Platform map: the bench default, or the SoC map from spike_soc
struct map_t {
    uint64_t mem_base = 0;
    uint64_t mem_size = uint64_t(1) << ADDR_BITS;
    uint64_t rom_base = 0;
    uint64_t rom_size = 0;
    uint64_t reset_pc = 0;
};
map_t map;

// The DUT's uncached access of the instruction about to be stepped (spike_mmio)
struct mmio_feed_t {
    bool     valid = false;
    bool     write = false;
    uint64_t addr = 0;
    uint64_t rdata = 0;          // bus byte lanes
};
mmio_feed_t feed;
bool        amo_insn = false;    // the stepped instruction is an AMO / LR / SC (opcode 0x2F)
unsigned    xlen;

// [a, a + len) inside [base, base + size)
bool inside(reg_t a, size_t len, uint64_t base, uint64_t size) {
    return a >= base && a - base < size && len <= size - (a - base);
}

class core_sim_t : public simif_t {
public:
    std::vector<uint8_t> image;                     // program (+ data) image from mem_base
    std::vector<uint8_t> dmem;                      // DRAM / bench RAM
    std::vector<uint8_t> rom;                       // boot ROM (SoC)
    std::vector<std::pair<uint64_t, uint64_t>> devices;   // {base, size}
    cfg_t   cfg;
    std::map<size_t, processor_t*> harts;

    char* addr_to_mem(reg_t) override { return nullptr; }   // all accesses go through mmio_* below
    bool reservable(reg_t a) override { return in_mem(a, 1); }   // LR/SC on main memory only
    bool mmio_fetch(reg_t a, size_t len, uint8_t* b) override {
        if (in_mem(a, len)) return copy(dmem.data() + (a - map.mem_base), len, b);
        if (in_rom(a, len)) return copy(rom.data() + (a - map.rom_base), len, b);
        return false;
    }
    bool mmio_load(reg_t a, size_t len, uint8_t* b) override {
        if (in_mem(a, len)) return copy(dmem.data() + (a - map.mem_base), len, b);
        if (in_rom(a, len)) return copy(rom.data() + (a - map.rom_base), len, b);   // an AMO faults on the store
        if (amo_insn || !in_dev(a, len) || !feed.valid || feed.write || feed.addr != a) return false;
        for (size_t i = 0; i < len; i++) b[i] = uint8_t(feed.rdata >> (8 * ((a + i) % (xlen / 8))));
        return true;
    }
    bool mmio_store(reg_t a, size_t len, const uint8_t* b) override {
        if (in_mem(a, len)) {
            for (size_t i = 0; i < len; i++) dmem[a - map.mem_base + i] = b[i];
            return true;
        }
        return !amo_insn && in_dev(a, len);
    }
    void proc_reset(unsigned) override {}
    const cfg_t& get_cfg() const override { return cfg; }
    const std::map<size_t, processor_t*>& get_harts() const override { return harts; }
    const char* get_symbol(uint64_t) override { return nullptr; }

private:
    static bool in_mem(reg_t a, size_t len) { return inside(a, len, map.mem_base, map.mem_size); }
    static bool in_rom(reg_t a, size_t len) { return inside(a, len, map.rom_base, map.rom_size); }
    bool in_dev(reg_t a, size_t len) const {
        for (const auto& [base, size] : devices)
            if (inside(a, len, base, size)) return true;
        return false;
    }
    static bool copy(const uint8_t* m, size_t len, uint8_t* b) {
        std::memcpy(b, m, len);
        return true;
    }
};

core_sim_t*  sim;
processor_t* proc;
FILE*        devnull;
std::ostream nullout(nullptr);
std::string  isa;
uint32_t     mvendorid;

uint64_t mask(uint64_t v) { return xlen == 64 ? v : (v & 0xFFFFFFFFull); }

void apply_profile() {
    state_t* s = proc->get_state();
    auto& m = s->csrmap;
    m.erase(CSR_MSECCFG);
    if (xlen == 32) m.erase(CSR_MSECCFGH);
    m[CSR_MISA]      = std::make_shared<const_csr_t>(proc, CSR_MISA, s->misa->read());
    m[CSR_MVENDORID] = std::make_shared<const_csr_t>(proc, CSR_MVENDORID, mvendorid);
    m[CSR_MARCHID]   = std::make_shared<const_csr_t>(proc, CSR_MARCHID, 0);
    m.erase(CSR_MCOUNTINHIBIT);
    m.erase(CSR_SCONTEXT);
}

// The instruction word at pc, 0 if the fetch faults. Spike's own translated
// fetch path, two 16-bit parcels (mmu.h fetch_jump_table): load_insn would
// return only 16 bits of a word whose low bits are not 11.
uint32_t insn_at(uint64_t pc) {
    try {
        return proc->get_mmu()->fetch_jump_table<uint32_t>(pc);
    } catch (trap_t&) {
        return 0;
    }
}

}  // namespace

extern "C" {

// SoC map (before spike_init): DRAM at mem_base of 2^mem_log2 bytes, a boot ROM of
// 2^rom_log2 bytes at rom_base (0: none), the PC after reset
void spike_soc(uint64_t mem_base, int mem_log2, uint64_t rom_base, int rom_log2, uint64_t reset_pc) {
    map.mem_base = mem_base;
    map.mem_size = uint64_t(1) << mem_log2;
    map.rom_base = rom_base;
    map.rom_size = rom_log2 ? uint64_t(1) << rom_log2 : 0;
    map.reset_pc = reset_pc;
}

// One I/O device of 2^log2 bytes at base (after spike_init)
void spike_device(uint64_t base, int log2) {
    sim->devices.emplace_back(base, uint64_t(1) << log2);
}

// Boot ROM word idx (32 bits, little-endian), after spike_init
void spike_rom_word(int idx, unsigned int w) {
    for (int i = 0; i < 4; i++)
        if (size_t(4 * idx + i) < sim->rom.size()) sim->rom[4 * idx + i] = uint8_t(w >> (8 * i));
}

// The DUT's uncached access of the next step (none: valid = 0)
void spike_mmio(svBit valid, svBit write, uint64_t addr, uint64_t rdata) {
    feed = {bool(valid), bool(write), addr, rdata};
}

// Load the program image ($readmemb format: one 32-bit word per line) and
// build the hart. Returns 0 on success.
int spike_init(int xlen_in, const char* image, unsigned int mvendorid_in, const char* data_image) {
    xlen = unsigned(xlen_in);
    mvendorid = mvendorid_in;
    sim = new core_sim_t();

    sim->dmem.assign(map.mem_size, 0);
    sim->rom.assign(map.rom_size, 0);
    auto put = [](size_t a, uint8_t v) {
        if (a >= sim->image.size()) sim->image.resize(a + 1, 0);
        sim->image[a] = v;
    };

    std::ifstream f(image);
    if (!f) { std::fprintf(stderr, "spike_dpi: cannot open %s\n", image); return 1; }
    std::string line;
    size_t addr = 0;
    while (std::getline(f, line) && addr + 4 <= map.mem_size) {
        if (line.size() < 32 || line.find_first_not_of("01\r") != std::string::npos) continue;
        uint32_t w = uint32_t(std::stoul(line.substr(0, 32), nullptr, 2));
        for (int i = 0; i < 4; i++) put(addr++, uint8_t(w >> (8 * i)));
    }

    // The optional XLEN-word data image overlays the same bytes as in the bench.
    std::ifstream data(data_image);
    uint64_t word;
    addr = 0;
    while (addr + xlen / 8 <= map.mem_size && (data >> std::hex >> word))
        for (unsigned i = 0; i < xlen / 8; i++) put(addr++, uint8_t(word >> (8 * i)));

    isa = "rv" + std::to_string(xlen) + "imaf_zicsr_zicntr_zifencei_sstc";
    sim->cfg.isa = isa.c_str();
    sim->cfg.priv = "MSU";
    sim->cfg.wfi_as_nop = true;
    sim->cfg.trigger_count = 0;      // the core implements Sdtrig with zero triggers (tselect/tdata1-3/tinfo read 0)
    devnull = std::fopen("/dev/null", "w");
    proc = new processor_t(sim->cfg.isa, sim->cfg.priv, &sim->cfg, sim, 0, false, devnull, nullout);
    // Sv32 (RV32) or up to Sv57 (RV64), ASID bits kept (IMPL_MMU_ASID default). Before
    // the first spike_reset: csr_init (state_t::reset) builds mstatus/satp/menvcfg with
    // has_mmu() then (csrs.cc:584, csr_init.cc:241)
    proc->set_max_vaddr_bits(xlen == 32 ? 32 : 57);
    sim->harts[0] = proc;
    proc->enable_log_commits();   // rebuilds the opcode map; fills log_reg_write / log_mem_write
    return 0;
}

void spike_reset() {
    proc->reset();
    proc->get_state()->pc = map.reset_pc;
    for (int i = 0; i < 32; i++)                          // profile: f0-f31 reset to +0 (NaN-boxed)
        proc->get_state()->FPR.write(i, freg_t{{0xFFFFFFFF00000000ull, ~0ull}});
    std::fill(sim->dmem.begin(), sim->dmem.end(), 0);
    std::copy(sim->image.begin(), sim->image.end(), sim->dmem.begin());
    apply_profile();
}

// One step: an interrupt taken before the instruction, an exception, or one
// retired instruction. Outputs mirror riscv_iss_pkg::iss_commit_t.
void spike_step(svBit ext, svBit tmr, svBit sw, svBit sext, uint64_t csr_rdata, uint64_t mtime,
                uint64_t* pc, unsigned int* insn, svBit* trap, svBit* interrupt,
                uint64_t* cause, uint64_t* tval,
                svBit* rd_we, int* rd, uint64_t* rd_val,
                svBit* frd_we, int* frd, unsigned int* frd_val,
                svBit* st_we, uint64_t* st_addr, int* st_size, uint64_t* st_data,
                uint64_t* next_pc) {
    state_t* s = proc->get_state();
    s->mip->backdoor_write_with_mask(MIP_MEIP | MIP_MTIP | MIP_MSIP | MIP_SEIP,
                                     (ext ? MIP_MEIP : 0) | (tmr ? MIP_MTIP : 0) | (sw ? MIP_MSIP : 0) |
                                     (sext ? MIP_SEIP : 0));
    s->time->sync(mtime);
    s->log_reg_write.clear();
    s->log_mem_read.clear();
    s->log_mem_write.clear();

    *pc = mask(s->pc);
    *insn = insn_at(s->pc);
    const uint32_t in = *insn;
    amo_insn = (in & 0x7F) == 0x2F;
    const reg_t fflags_before = s->fflags->read();
    const reg_t fs_before = s->mstatus->read() & MSTATUS_FS;

    proc->step(1);

    const auto& w = s->log_reg_write;
    const bool trapped_m = w.count((CSR_MEPC << 4) | 4) && w.count((CSR_MCAUSE << 4) | 4);
    const bool trapped_s = w.count((CSR_SEPC << 4) | 4) && w.count((CSR_SCAUSE << 4) | 4);
    const bool trapped = trapped_m || trapped_s;
    *trap = trapped;
    *interrupt = 0; *cause = 0; *tval = 0;
    *rd_we = 0; *rd = 0; *rd_val = 0;
    *frd_we = 0; *frd = 0; *frd_val = 0;
    *st_we = 0; *st_addr = 0; *st_size = 0; *st_data = 0;

    if (trapped) {
        // the delegated trap lands in the S registers
        csr_t_p c = trapped_s ? s->nonvirtual_scause : s->mcause;
        csr_t_p t = trapped_s ? s->nonvirtual_stval : s->mtval;
        *cause = mask(c->read());
        *interrupt = (*cause >> (xlen - 1)) & 1;
        if (!*interrupt && (*cause == CAUSE_ILLEGAL_INSTRUCTION || *cause == CAUSE_BREAKPOINT))
            t->write(0);                                           // profile: mtval/stval = 0
        *tval = mask(t->read());
    } else {
        for (const auto& [key, val] : w) {
            const int r = int(key >> 4);
            if ((key & 0xF) == 0 && r != 0) { *rd_we = 1; *rd = r; *rd_val = mask(val.v[0]); }
            if ((key & 0xF) == 1)           { *frd_we = 1; *frd = r; *frd_val = uint32_t(val.v[0]); }
        }
        if (!s->log_mem_write.empty()) {
            const auto& [a, v, size] = s->log_mem_write.front();
            *st_we = 1; *st_addr = mask(a); *st_size = size;
            *st_data = size == 8 ? v : (v & ((uint64_t(1) << (8 * size)) - 1));
        }
        // profile: mcycle / cycle (and the RV32 high halves) read the DUT's value
        const uint32_t csr = in >> 20, f3 = (in >> 12) & 7;
        if ((in & 0x7F) == 0x73 && f3 != 0 && f3 != 4 &&
            (csr == CSR_MCYCLE || csr == CSR_CYCLE || csr == CSR_MCYCLEH || csr == CSR_CYCLEH) && *rd_we) {
            const reg_t v = xlen == 32 ? reg_t(int64_t(int32_t(csr_rdata))) : csr_rdata;
            s->XPR.write(*rd, v);
            *rd_val = mask(v);
        }
        // profile: FP operations do not accrue fflags, so only an FP register write
        // dirties FS (Spike also dirties it when a flag would be raised)
        if ((in & 0x7F) == 0x53) {
            s->fflags->write(fflags_before);
            if (!*frd_we)
                s->mstatus->write((s->mstatus->read() & ~reg_t(MSTATUS_FS)) | fs_before);
        }
    }
    *next_pc = mask(s->pc);
}

}  // extern "C"
