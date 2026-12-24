// Used by execute_predictor_pkg, csr_predictor_pkg, commit_checker and the pmp, mem_flat and fetch predictors via import.
package riscv_iss_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import flp_ref_pkg::*;
    import rvc_ref_pkg::*;

    localparam int  XLEN    = FINAL_DATA_WIDTH;
    localparam bit  IS_RV64 = (XLEN == 64);
    localparam logic [31:0] MVENDORID_VALUE = 32'h0;
    localparam logic [63:0] MSTATUS_UXL64   = 64'h2_0000_0000;
    localparam logic [63:0] MSTATUS_SXL64   = 64'h8_0000_0000;
    localparam logic [63:0] SSTATUS_MASK64  = IS_RV64 ? 64'h8000_0002_000C_6122 : 64'h800C_6122;

    localparam int  TR_OK     = 0;
    localparam int  TR_PAGE   = 1;
    localparam int  TR_ACCESS = 2;

    typedef logic [XLEN-1:0] xlen_t;

    localparam int          SOC_DEVS = 4;
    localparam logic [31:0] SOC_DEV_BASE [SOC_DEVS] = '{SOC_FINISHER_BASE, SOC_CLINT_BASE, SOC_PLIC_BASE, SOC_UART_BASE};
    localparam int          SOC_DEV_LOG2 [SOC_DEVS] = '{SOC_FINISHER_LOG2, SOC_CLINT_LOG2, SOC_PLIC_LOG2, SOC_UART_LOG2};

    logic [31:0] soc_rom_words [$];

    typedef struct {
        xlen_t       pc;
        logic [31:0] insn;
        bit          trap;
        bit          to_s;
        bit          interrupt;
        xlen_t       cause;
        xlen_t       tval;
        bit          rd_we;
        int          rd;
        xlen_t       rd_val;
        bit          frd_we;
        int          frd;
        logic [63:0] frd_val;
        bit          st_we;
        xlen_t       st_addr;
        int          st_size;
        logic [63:0] st_data;
        xlen_t       next_pc;
    } iss_commit_t;

    // Used by execute_predictor_pkg, pmp_predictor_pkg, csr_predictor_pkg, fetch_predictor_pkg, mem_flat_predictor_pkg and commit_checker as the ISA model.
    class riscv_iss;

        pma_map_t    pma_map = BENCH_MAP;
        xlen_t       reset_pc = '0;

        xlen_t       pc;
        xlen_t       x [32];
        logic [63:0] f [32];
        logic [1:0]  priv;
        bit          mstatus_mie, mstatus_mpie;
        logic [1:0]  mstatus_mpp;
        bit          mstatus_mprv, mstatus_tw;
        bit          mstatus_sie, mstatus_spie, mstatus_spp, mstatus_tsr;
        bit          mstatus_sum, mstatus_mxr, mstatus_tvm;
        vm_mode_t    satp_mode;
        logic [MMU_ASID_W-1:0] satp_asid;
        logic [MMU_PPN_W-1:0]  satp_ppn;
        bit          menvcfg_fiom, senvcfg_fiom;
        bit          menvcfg_stce;
        logic [63:0] stimecmp;
        logic [2:0]  mcounteren;
        logic [2:0]  scounteren;
        bit          mie_meie, mie_mtie, mie_msie, mie_seie, mie_stie, mie_ssie;
        bit          mip_ssip, mip_stip, mip_seip_sw;
        logic [2:0]  mideleg;
        logic [19:0] medeleg;
        xlen_t       mtvec, mscratch, mepc, mcause, mtval;
        xlen_t       stvec, sscratch, sepc, scause, stval;
        bit          last_trap_to_s;
        logic [63:0] minstret;
        bit [1:0]    mstatus_fs;
        logic [4:0]  fflags;
        logic [2:0]  frm;
        logic [7:0]  pmpcfg [PMP_ENTRIES];
        logic [PMP_ADDR_W-1:0] pmpaddr [PMP_ENTRIES];
        bit          res_valid;
        logic [63:0] res_addr;

        logic [7:0]  dmem [int];
        logic [7:0]  dmem_init [int];

        bit          irq_ext, irq_tmr, irq_sw, irq_sext;
        xlen_t       dut_csr_rdata;
        logic [63:0] mtime;

        bit          uc_valid, uc_write;
        logic [63:0] uc_addr;
        xlen_t       uc_rdata, uc_wdata;
        logic [XLEN/8-1:0] uc_be;
        bit          uc_used;
        string       uc_err;

        // Constructs the model and resets it.
        function new();
            reset();
        endfunction

        // Resets architectural state to the boot values.
        function void reset();
            pc = reset_pc;
            foreach (x[i]) x[i] = '0;
            foreach (f[i]) f[i] = '0;
            priv = 2'b11;
            mstatus_mie = 0;
            mstatus_mpie = 0;
            mstatus_mpp = 2'b00;
            mstatus_mprv = 0;
            mstatus_tw = 0;
            mcounteren = '0;
            mstatus_sie = 0;
            mstatus_spie = 0;
            mstatus_spp = 0;
            mstatus_tsr = 0;
            scounteren = '0;
            mstatus_sum = 0;
            mstatus_mxr = 0;
            mstatus_tvm = 0;
            satp_mode = Bare;
            satp_asid = '0;
            satp_ppn = '0;
            menvcfg_fiom = 0;
            menvcfg_stce = 0;
            stimecmp = '0;
            senvcfg_fiom = 0;
            mie_meie = 0;
            mie_mtie = 0;
            mie_msie = 0;
            mie_seie = 0;
            mie_stie = 0;
            mie_ssie = 0;
            mip_ssip = 0;
            mip_stip = 0;
            mip_seip_sw = 0;
            mideleg = '0;
            medeleg = '0;
            mtvec = '0;
            mscratch = '0;
            mepc = '0;
            mcause = '0;
            mtval = '0;
            stvec = '0;
            sscratch = '0;
            sepc = '0;
            scause = '0;
            stval = '0;
            last_trap_to_s = 0;
            minstret = '0;
            fflags = '0;
            frm = '0;
            mstatus_fs = 2'b00;
            foreach(pmpcfg[i])
            begin
                pmpcfg[i] = (i == 0) ? 8'h1F : '0;
                pmpaddr[i] = (i == 0) ? '1 : '0;
            end
            res_valid = 0;
            res_addr = '0;
            dmem = dmem_init;
        endfunction

        // Loads a binary program image into data memory, one 32-bit instruction per line.
        function void load_image(string path);
            int fd, n;
            string line;
            dmem_init.delete();
            fd = $fopen(path, "r");
            if(fd == 0)
            begin
                `uvm_error("riscv_iss", {"cannot open ", path})
                return;
            end
            n = 0;
            while(!$feof(fd))
            begin
                logic [31:0] w;
                if($fscanf(fd, "%b\n", w) == 1)
                begin
                    for(int i = 0; i < 4; i++)
                        if(w[8*i +: 8] != 0)
                            dmem_init[paddr(pma_map.MemBase) + 4*n+i] = w[8*i +: 8];
                    n++;
                end
                else
                    void'($fgets(line, fd));
            end
            $fclose(fd);
            dmem = dmem_init;
        endfunction

        // Loads a hex data image into data memory, one XLEN-bit little-endian word per line.
        function void load_data(string path);
            int fd, n;
            xlen_t w;
            fd = $fopen(path, "r");
            if(fd == 0)
            begin
                `uvm_error("riscv_iss", {"cannot open ", path})
                return;
            end
            n = 0;
            while($fscanf(fd, "%h", w) == 1)
            begin
                for(int i = 0; i < XLEN/8; i++)
                    dmem_init[paddr(pma_map.MemBase) + n*(XLEN/8) + i] = w[8*i +: 8];
                n++;
            end
            $fclose(fd);
            dmem = dmem_init;
        endfunction

        // Loads boot ROM words into data memory at RomBase.
        function void load_rom(logic [31:0] words [$]);
            foreach(words[n])
                for(int i = 0; i < 4; i++)
                    dmem_init[paddr(pma_map.RomBase) + 4*n + i] = words[n][8*i +: 8];
            dmem = dmem_init;
        endfunction

        // Converts the low 32 bits of a physical address to an int index.
        function automatic int paddr(logic [63:0] a);
            return int'(a[31:0]);
        endfunction

        // Tells whether an address lies in the I/O window.
        function automatic bit in_io(logic [63:0] a);
            return (pma_map.IoBase != pma_map.IoLimit) && (a >= pma_map.IoBase) && (a < pma_map.IoLimit);
        endfunction

        // Tells whether an I/O address falls inside one of the SoC devices.
        function automatic bit io_device(logic [63:0] a);
            foreach(SOC_DEV_BASE[d])
                if((a >> SOC_DEV_LOG2[d]) == (64'(SOC_DEV_BASE[d]) >> SOC_DEV_LOG2[d]))
                    return 1;
            return 0;
        endfunction

        // Records the DUT uncached access of the step about to run; all zero means none.
        function void set_mmio(bit valid, bit write, logic [63:0] addr, xlen_t rdata, xlen_t wdata,
                               logic [XLEN/8-1:0] be);
            uc_valid = valid;
            uc_write = write;
            uc_addr  = addr;
            uc_rdata = rdata;
            uc_wdata = wdata;
            uc_be    = be;
            uc_used  = 0;
            uc_err   = "";
        endfunction

        // PMA of a physical address.
        function automatic bit pma_ok(logic [63:0] a, int kind, bit amo);
            bit io, rom, mem;
            io  = in_io(a);
            if(io && !io_device(a))
                return 0;
            rom = !io && (pma_map.RomLog2 != 0) && ((a >> pma_map.RomLog2) == (pma_map.RomBase >> pma_map.RomLog2));
            mem = !io && !rom && ((a >> pma_map.MemLog2) == (pma_map.MemBase >> pma_map.MemLog2));
            if(amo)
                return mem;
            // Selects the regions that a load, store or fetch may touch.
            case(kind)
                0:       return io || rom || mem;
                1:       return io || mem;
                default: return rom || mem;
            endcase
        endfunction

        // Checks that a PTE lives in cacheable main memory (memory or ROM; Ssccptr).
        function automatic bit pma_pte_ok(logic [63:0] a);
            return pma_ok(a, 2, 1'b0);
        endfunction

        // The first intersecting region must contain every byte.
        function automatic bit pmp_ok(logic [PMP_PA_W-1:0] pa, int size, int kind, logic [1:0] mode);
            longint unsigned first_byte, end_byte, raw, lo, hi;
            first_byte = pa;
            end_byte = first_byte + size;
            foreach(pmpcfg[i])
            begin
                raw = pmpaddr[i];
                // Selects the address range that a PMP entry covers from its A field.
                case(pmpcfg[i][4:3])
                    2'b01: begin
                        lo = (i == 0) ? 0 : 64'(pmpaddr[i-1]) << 2;
                        hi = raw << 2;
                    end
                    2'b10: begin
                        lo = raw << 2;
                        hi = lo + 4;
                    end
                    2'b11: begin
                        lo = (raw & (raw + 1)) << 2;
                        hi = ((raw | (raw + 1)) + 1) << 2;
                    end
                    default: continue;
                endcase
                if(lo < hi && first_byte < hi && end_byte > lo)
                    return first_byte >= lo && end_byte <= hi &&
                           ((mode == 2'b11 && !pmpcfg[i][7]) || pmpcfg[i][kind]);
            end
            return mode == 2'b11;
        endfunction

        // Effective mode of data accesses: MPRV affects data accesses only.
        function automatic logic [1:0] data_mode();
            return mstatus_mprv ? mstatus_mpp : priv;
        endfunction

        // Translates a virtual address through the page tables and checks the physical address against PMA and PMP.
        function automatic int translate(xlen_t va, int size, int kind, logic [1:0] mode,
                                         output logic [63:0] pa, input bit amo = 1'b0);
            localparam int PTE_BYTES = 1 << MMU_PTE_OFF_W;
            logic [63:0] base, pte_pa, pte, ppn, idx, low;
            logic signed [63:0] top;
            pa = 64'(va);
            if(satp_mode != Bare && (mode != 2'b11))
            begin
                top = $signed(64'(va)) >>> (vm_va_bits(satp_mode) - 1);
                if(IS_RV64 && top != 0 && top != -1)
                    return TR_PAGE;
                base = 64'(satp_ppn) << 12;
                for(int level = vm_levels(satp_mode) - 1; level >= 0; level--)
                begin
                    idx = (64'(va) >> (12 + level * MMU_IDX_W)) & ((64'd1 << MMU_IDX_W) - 1);
                    pte_pa = base + idx * PTE_BYTES;
                    if(!pma_pte_ok(pte_pa) || !pmp_ok(PMP_PA_W'(pte_pa), PTE_BYTES, 0, 2'b01))
                        return TR_ACCESS;
                    pte = 64'(load(pte_pa, PTE_BYTES));
                    ppn = (pte >> 10) & ((64'd1 << MMU_PPN_W) - 1);
                    // Dispatches on the PTE classification: pointer, leaf or page fault.
                    case(vm_ref_pkg::pte_eval(pte, level))
                        vm_ref_pkg::PTE_POINTER:
                            base = ppn << 12;
                        vm_ref_pkg::PTE_LEAF:
                        begin
                            if(vm_ref_pkg::pte_check({pte[7], pte[6], pte[4], pte[3], pte[2], pte[1]},
                                                       kind == 2, kind == 1, priv_mode_t'(mode),
                                                       mstatus_sum, mstatus_mxr))
                                return TR_PAGE;
                            low = (64'd1 << (12 + level * MMU_IDX_W)) - 1;
                            pa = ((ppn << 12) & ~low) | (64'(va) & low);
                            break;
                        end
                        default:
                            return TR_PAGE;
                    endcase
                end
            end
            if(!pma_ok(pa, kind, amo) || !pmp_ok(PMP_PA_W'(pa), size, kind, mode))
                return TR_ACCESS;
            return TR_OK;
        endfunction

        // Translates a data access of 1 to 8 bytes at any alignment and splits it at the 4 KiB boundary.
        function automatic int translate_data(xlen_t va, int size, int kind, logic [1:0] mode,
                                              output logic [63:0] pa_lo, output logic [63:0] pa_hi,
                                              output int lo_size, output xlen_t tv);
            int  tr;
            bit  misaligned;
            misaligned = (va & xlen_t'(size - 1)) != 0;
            lo_size = size;
            if(int'(va[11:0]) + size > 4096)
                lo_size = 4096 - int'(va[11:0]);
            pa_hi = '0;
            tv = va;
            tr = translate(va, lo_size, kind, mode, pa_lo);
            if(tr == TR_OK && misaligned && in_io(pa_lo))
                tr = TR_ACCESS;
            if(tr == TR_OK && lo_size != size)
            begin
                tv = va + xlen_t'(lo_size);
                tr = translate(tv, size - lo_size, kind, mode, pa_hi);
                if(tr == TR_OK && in_io(pa_hi))
                    tr = TR_ACCESS;
            end
            return tr;
        endfunction

        // Loads a value from the parts that translate_data() produced.
        function automatic xlen_t load_parts(logic [63:0] pa_lo, logic [63:0] pa_hi, int lo_size, int size);
            xlen_t v;
            v = load(pa_lo, lo_size);
            if(lo_size != size)
                v = v | (load(pa_hi, size - lo_size) << (8 * lo_size));
            return v;
        endfunction

        // Stores a value into the parts that translate_data() produced.
        function automatic void store_parts(logic [63:0] pa_lo, logic [63:0] pa_hi, int lo_size, int size, xlen_t v);
            store(pa_lo, lo_size, v);
            if(lo_size != size)
                store(pa_hi, size - lo_size, v >> (8 * lo_size));
        endfunction

        // Loads size bytes from physical memory or from an I/O device.
        function automatic xlen_t load(logic [63:0] a, int size);
            xlen_t v = '0;
            if(in_io(a))
                return mmio_load(a, size);
            for(int i = 0; i < size; i++)
            begin
                int b = paddr(a + 64'(i));
                v[8*i +: 8] = dmem.exists(b) ? dmem[b] : 8'h0;
            end
            return v;
        endfunction

        // Fetches one 16-bit instruction parcel.
        function automatic logic [15:0] fetch(logic [63:0] a);
            return 16'(load(a, 2));
        endfunction

        // Stores size bytes to physical memory or to an I/O device.
        function automatic void store(logic [63:0] a, int size, xlen_t v);
            if(in_io(a))
                mmio_store(a, size, v);
            else
                for(int i = 0; i < size; i++)
                    dmem[paddr(a + 64'(i))] = v[8*i +: 8];
        endfunction

        // Returns the I/O load value that the DUT read from its bus byte lanes, and flags a mismatch.
        function automatic xlen_t mmio_load(logic [63:0] a, int size);
            xlen_t v = '0;
            uc_used = 1;
            if(!uc_valid || uc_write || (uc_addr != a))
                uc_err = $sformatf("I/O load [%h] size %0d: DUT uncached access valid=%0d write=%0d addr=%h",
                                   a, size, uc_valid, uc_write, uc_addr);
            for(int i = 0; i < size; i++)
                v[8*i +: 8] = uc_rdata[8*((int'(a[2:0]) + i) % (XLEN/8)) +: 8];
            return v;
        endfunction

        // Checks that the DUT writes this I/O address, these byte lanes and this data.
        function automatic void mmio_store(logic [63:0] a, int size, xlen_t v);
            logic [XLEN/8-1:0] be = '0;
            bit data_ok = 1;
            int lane;
            uc_used = 1;
            for(int i = 0; i < size; i++)
            begin
                lane = (int'(a[2:0]) + i) % (XLEN/8);
                be[lane] = 1'b1;
                if(uc_wdata[8*lane +: 8] !== v[8*i +: 8])
                    data_ok = 0;
            end
            if(!uc_valid || !uc_write || (uc_addr != a) || (uc_be !== be) || !data_ok)
                uc_err = $sformatf("I/O store [%h] size %0d data %h strb %b: DUT uncached access valid=%0d write=%0d addr=%h data %h strb %b",
                                   a, size, v, be, uc_valid, uc_write, uc_addr, uc_wdata, uc_be);
        endfunction

        // Sign-extends a 32-bit value to XLEN.
        function automatic xlen_t sext32(logic [31:0] v);
            return xlen_t'(signed'(v));
        endfunction

        // Sign-extends the low bits of v to XLEN.
        function automatic xlen_t sext(xlen_t v, int bits);
            xlen_t m = xlen_t'(1) << (bits - 1);
            v = v & ((xlen_t'(1) << bits) - 1);
            return (v ^ m) - m;
        endfunction

        // Builds the mstatus value from the model fields.
        function automatic xlen_t mstatus_value();
            xlen_t v = '0;
            v[3]  = mstatus_mie;
            v[7]  = mstatus_mpie;
            v[12:11] = mstatus_mpp;
            v[14:13] = mstatus_fs;
            v[1]  = mstatus_sie;
            v[5]  = mstatus_spie;
            v[8]  = mstatus_spp;
            v[17] = mstatus_mprv;
            v[21] = mstatus_tw;
            v[22] = mstatus_tsr;
            v[18] = mstatus_sum;
            v[19] = mstatus_mxr;
            v[20] = mstatus_tvm;
            v[XLEN-1] = (mstatus_fs == 2'b11);
            if(IS_RV64)
                v = v | MSTATUS_UXL64[XLEN-1:0] | MSTATUS_SXL64[XLEN-1:0];
            return v;
        endfunction

        // Spreads mideleg to the mip/mie bit positions.
        function automatic xlen_t deleg_mask();
            xlen_t m = '0;
            m[9] = mideleg[2];
            m[5] = mideleg[1];
            m[1] = mideleg[0];
            return m;
        endfunction

        // Builds the mie value from the model enable bits.
        function automatic xlen_t mie_value();
            xlen_t v = '0;
            v[11] = mie_meie;
            v[7] = mie_mtie;
            v[3] = mie_msie;
            v[9] = mie_seie;
            v[5] = mie_stie;
            v[1] = mie_ssie;
            return v;
        endfunction

        // Updates the STIP bit from the timer compare while menvcfg.STCE is set (Sstc).
        function automatic void time_sync();
            if(menvcfg_stce)
                mip_stip = (mtime >= stimecmp);
        endfunction

        // Builds the mip value as read: M bits come from the lines and SEIP is the software bit OR the line.
        function automatic xlen_t mip_value();
            xlen_t v = '0;
            v[11] = irq_ext;
            v[7] = irq_tmr;
            v[3] = irq_sw;
            v[9] = mip_seip_sw | irq_sext;
            v[5] = menvcfg_stce ? (mtime >= stimecmp) : mip_stip;
            v[1] = mip_ssip;
            return v;
        endfunction

        // Returns 1 and sets v when the CSR exists and is accessible, else 0.
        function automatic bit csr_read(logic [11:0] a, output xlen_t v);
            v = '0;
            if(a[9:8] > priv)
                return 0;
            if(a inside {12'h001, 12'h002, 12'h003} && mstatus_fs == 2'b00)
                return 0;
            if(a == 12'h180 && priv == 2'b01 && mstatus_tvm)
                return 0;
            if(a inside {12'h14D, 12'h15D} && priv == 2'b01 && (!menvcfg_stce || !mcounteren[1]))
                return 0;
            for(int i = 0; i < 3; i++)
                if((a inside {12'hC00 + 12'(i), 12'hC80 + 12'(i)}) &&
                   (((priv != 2'b11) && !mcounteren[i]) || ((priv == 2'b00) && !scounteren[i])))
                    return 0;
            // Selects the value of the CSR a.
            case(a)
                12'h001: v = xlen_t'(fflags);
                12'h002: v = xlen_t'(frm);
                12'h003: v = xlen_t'({frm, fflags});
                12'h300: v = mstatus_value();
                12'h301: v = {(IS_RV64 ? 2'd2 : 2'd1), {(XLEN-2){1'b0}}} |
                             (xlen_t'(1) << 8) | (xlen_t'(1) << 12) | (xlen_t'(1) << 5) |
                             (xlen_t'(1) << 3) |
                             (xlen_t'(1) << 18) | (xlen_t'(1) << 20) | xlen_t'(1) |
                             (xlen_t'(1) << 2);
                12'h302: v = xlen_t'(medeleg);
                12'h303: v = deleg_mask();
                12'h304: v = mie_value();
                12'h100: v = mstatus_value() & xlen_t'(SSTATUS_MASK64);
                12'h104: v = mie_value() & deleg_mask();
                12'h105: v = stvec;
                12'h106: v = xlen_t'(scounteren);
                12'h10A: v = xlen_t'(senvcfg_fiom);
                12'h180: v = IS_RV64 ? xlen_t'({satp_mode, satp_asid, satp_ppn})
                                     : xlen_t'({satp_mode == Sv32, satp_asid, satp_ppn});
                12'h140: v = sscratch;
                12'h141: v = sepc;
                12'h142: v = scause;
                12'h143: v = stval;
                12'h144: v = mip_value() & deleg_mask();
                12'h312: begin
                             if(IS_RV64)
                                 return 0;
                             v = '0;
                         end
                12'h305: v = mtvec;
                12'h306: v = xlen_t'(mcounteren);
                12'h30A: begin
                             v = xlen_t'(menvcfg_fiom);
                             if(IS_RV64)
                                 v[XLEN-1] = menvcfg_stce;
                         end
                12'h31A: begin
                             if(IS_RV64)
                                 return 0;
                             v = '0;
                             v[XLEN-1] = menvcfg_stce;
                         end
                12'h14D: v = stimecmp[XLEN-1:0];
                12'h15D: begin
                             if(IS_RV64)
                                 return 0;
                             v = xlen_t'(stimecmp[63:32]);
                         end
                12'h340: v = mscratch;
                12'h341: v = mepc;
                12'h342: v = mcause;
                12'h343: v = mtval;
                12'h344: v = mip_value();
                12'h310: begin
                             if(IS_RV64)
                                 return 0;
                             v = '0;
                         end
                12'hB00, 12'hC00: v = dut_csr_rdata;
                12'hB80, 12'hC80: begin
                                      if(IS_RV64)
                                          return 0;
                                      v = dut_csr_rdata;
                                  end
                12'hC01: v = mtime[XLEN-1:0];
                12'hC81: begin
                             if(IS_RV64)
                                 return 0;
                             v = xlen_t'(mtime[63:32]);
                         end
                12'hB02, 12'hC02: v = minstret[XLEN-1:0];
                12'hB82, 12'hC82: begin
                                      if(IS_RV64)
                                          return 0;
                                      v = xlen_t'(minstret[63:32]);
                                  end
                12'h7A0, 12'h7A1, 12'h7A2, 12'h7A3, 12'h7A4: v = '0;
                12'hF11: v = xlen_t'(MVENDORID_VALUE);
                12'hF12, 12'hF13, 12'hF14, 12'hF15: v = '0;
                default: begin
                    if(a inside {[12'h3A0:12'h3AF]})
                    begin
                        int first = 4 * int'(a[3:0]);
                        if(IS_RV64 && a[0])
                            return 0;
                        for(int k = 0; k < XLEN/8 && first+k < PMP_ENTRIES; k++)
                            v[8*k +: 8] = pmpcfg[first+k];
                    end
                    else if(a inside {[12'h3B0:12'h3EF]})
                    begin
                        int i = int'(a) - 'h3B0;
                        if(i < PMP_ENTRIES)
                            v = xlen_t'(pmpaddr[i]);
                    end
                    else if(a == 12'h320 || (a >= 12'hB03 && a <= 12'hB1F) || (a >= 12'h323 && a <= 12'h33F) ||
                       (!IS_RV64 && a >= 12'hB83 && a <= 12'hB9F))
                        v = '0;
                    else
                        return 0;
                end
            endcase
            return 1;
        endfunction

        // Writes a CSR and its side effects; returns 1 if minstret was written.
        function automatic bit csr_write(logic [11:0] a, xlen_t v);
            // Selects the write behaviour of the CSR a.
            case(a)
                12'h001: begin
                             fflags = v[4:0];
                             mstatus_fs = 2'b11;
                         end
                12'h002: begin
                             frm = v[2:0];
                             mstatus_fs = 2'b11;
                         end
                12'h003: begin
                             {frm, fflags} = v[7:0];
                             mstatus_fs = 2'b11;
                         end
                12'h300: begin
                    mstatus_mie = v[3];
                    mstatus_mpie = v[7];
                    mstatus_mpp = (v[12:11] == 2'b10) ? 2'b00 : v[12:11];
                    mstatus_mprv = v[17];
                    mstatus_tw = v[21];
                    mstatus_fs = v[14:13];
                    mstatus_sie = v[1];
                    mstatus_spie = v[5];
                    mstatus_spp = v[8];
                    mstatus_tsr = v[22];
                    mstatus_sum = v[18];
                    mstatus_mxr = v[19];
                    mstatus_tvm = v[20];
                end
                12'h100: begin
                    mstatus_sie = v[1];
                    mstatus_spie = v[5];
                    mstatus_spp = v[8];
                    mstatus_fs = v[14:13];
                    mstatus_sum = v[18];
                    mstatus_mxr = v[19];
                end
                12'h302: medeleg = v[19:0] & 20'h8_B3FE;
                12'h180: begin
                    logic [63:0] w;
                    vm_mode_t m;
                    w = 64'(v);
                    m = IS_RV64 ? vm_mode_t'(w[63:60]) : (w[31] ? Sv32 : Bare);
                    if(IS_RV64 ? (m inside {Bare, Sv39, Sv48, Sv57}) : 1'b1)
                    begin
                        satp_mode = m;
                        satp_asid = MMU_ASID_W'(w >> (IS_RV64 ? 44 : 22));
                        satp_ppn = MMU_PPN_W'(w);
                    end
                end
                12'h30A: begin
                             menvcfg_fiom = v[0];
                             if(IS_RV64)
                                 menvcfg_stce = v[XLEN-1];
                         end
                12'h31A: if(!IS_RV64) menvcfg_stce = v[XLEN-1];
                12'h14D: stimecmp[XLEN-1:0] = v;
                12'h15D: if(!IS_RV64) stimecmp[63:32] = v[31:0];
                12'h10A: senvcfg_fiom = v[0];
                12'h303: mideleg = {v[9], v[5], v[1]};
                12'h304: begin
                    mie_meie = v[11];
                    mie_mtie = v[7];
                    mie_msie = v[3];
                    mie_seie = v[9];
                    mie_stie = v[5];
                    mie_ssie = v[1];
                end
                12'h104: begin
                    if(mideleg[2])
                        mie_seie = v[9];
                    if(mideleg[1])
                        mie_stie = v[5];
                    if(mideleg[0])
                        mie_ssie = v[1];
                end
                12'h344: begin
                             mip_seip_sw = v[9];
                             if(!menvcfg_stce)
                                 mip_stip = v[5];
                             mip_ssip = v[1];
                         end
                12'h144: if(mideleg[0]) mip_ssip = v[1];
                12'h105: stvec = {v[XLEN-1:2], 1'b0, v[0]};
                12'h106: scounteren = v[2:0];
                12'h140: sscratch = v;
                12'h141: sepc = {v[XLEN-1:1], 1'b0};
                12'h142: scause = v;
                12'h143: stval = v;
                12'h305: mtvec = {v[XLEN-1:2], 1'b0, v[0]};
                12'h306: mcounteren = v[2:0];
                12'h340: mscratch = v;
                12'h341: mepc = {v[XLEN-1:1], 1'b0};
                12'h342: mcause = v;
                12'h343: mtval = v;
                12'hB02: begin
                             minstret[XLEN-1:0] = v;
                             return 1;
                         end
                12'hB82: begin
                             if(!IS_RV64)
                                 minstret[63:32] = v[31:0];
                             return 1;
                         end
                default: begin
                    if(a inside {[12'h3A0:12'h3AF]} && (!IS_RV64 || !a[0]))
                    begin
                        int first = 4 * int'(a[3:0]);
                        for(int k = 0; k < XLEN/8 && first+k < PMP_ENTRIES; k++)
                            if(!pmpcfg[first+k][7])
                            begin
                                logic [7:0] cfg = v[8*k +: 8] & 8'h9F;
                                if(!cfg[0])
                                    cfg[1] = 0;
                                pmpcfg[first+k] = cfg;
                            end
                    end
                    else if(a inside {[12'h3B0:12'h3BF]})
                    begin
                        int i = int'(a[3:0]);
                        if(!pmpcfg[i][7] &&
                           !(i+1 < PMP_ENTRIES && pmpcfg[i+1][7] && pmpcfg[i+1][4:3] == 2'b01))
                            pmpaddr[i] = v[PMP_ADDR_W-1:0];
                    end
                end
            endcase
            return 0;
        endfunction

        // Decides whether an exception or interrupt is delegated to S-mode.
        function automatic bit trap_to_s(bit intr, int code);
            xlen_t dm = deleg_mask();
            return (priv != 2'b11) && (intr ? dm[code] : ((code < 20) && medeleg[code]));
        endfunction

        // Takes a trap: updates the trap CSRs, switches privilege and sets the next pc.
        function automatic void take_trap(ref iss_commit_t r, input bit intr,
                                          input int code, input xlen_t tv);
            r.trap = 1;
            r.interrupt = intr;
            r.cause = intr ? ((xlen_t'(1) << (XLEN-1)) | xlen_t'(code)) : xlen_t'(code);
            r.tval = intr ? '0 : tv;
            r.rd_we = 0;
            r.frd_we = 0;
            r.st_we = 0;
            r.to_s = trap_to_s(intr, code);
            last_trap_to_s = r.to_s;
            if(r.to_s)
            begin
                sepc = {pc[XLEN-1:1], 1'b0};
                scause = r.cause;
                stval = r.tval;
                mstatus_spie = mstatus_sie;
                mstatus_sie = 0;
                mstatus_spp = (priv == 2'b01);
                priv = 2'b01;
                if(intr && (stvec[1:0] == 2'b01))
                    r.next_pc = {stvec[XLEN-1:2], 2'b00} + xlen_t'(4 * code);
                else
                    r.next_pc = {stvec[XLEN-1:2], 2'b00};
            end
            else
            begin
                mepc = {pc[XLEN-1:1], 1'b0};
                mcause = r.cause;
                mtval = r.tval;
                mstatus_mpie = mstatus_mie;
                mstatus_mie = 0;
                mstatus_mpp = priv;
                priv = 2'b11;
                if(intr && (mtvec[1:0] == 2'b01))
                    r.next_pc = {mtvec[XLEN-1:2], 2'b00} + xlen_t'(4 * code);
                else
                    r.next_pc = {mtvec[XLEN-1:2], 2'b00};
            end
            pc = r.next_pc;
        endfunction

        // Selects the highest-priority enabled pending interrupt, or -1 if none.
        function automatic int irq_code(bit ext, bit tmr, bit sw, bit sline = 0);
            xlen_t pend, sel;
            bit    en_m, en_s;
            irq_ext = ext;
            irq_tmr = tmr;
            irq_sw = sw;
            irq_sext = sline;
            pend = mip_value() & mie_value();
            en_m = mstatus_mie || (priv != 2'b11);
            en_s = (priv == 2'b00) || ((priv == 2'b01) && mstatus_sie);
            sel = pend & ~deleg_mask() & {XLEN{en_m}};
            if(sel == 0)
                sel = pend & deleg_mask() & {XLEN{en_s}};
            if(sel[11])
                return 11;
            if(sel[3])
                return 3;
            if(sel[7])
                return 7;
            if(sel[9])
                return 9;
            if(sel[1])
                return 1;
            if(sel[5])
                return 5;
            return -1;
        endfunction

        // Returns the exception code for an ECALL from the current privilege.
        function automatic int ecall_code();
            return (priv == 2'b00) ? 8 : (priv == 2'b01) ? 9 : 11;
        endfunction

        // Tells whether MRET, SRET or WFI is illegal at the current privilege and status bits.
        function automatic bit sys_illegal(bit mret, bit sret, bit wfi);
            return (mret && (priv != 2'b11)) ||
                   (sret && ((priv == 2'b00) || ((priv == 2'b01) && mstatus_tsr))) ||
                   (wfi && (priv != 2'b11) && (mstatus_tw || (priv == 2'b00)));
        endfunction

        // Applies the SRET state change; the caller jumps to sepc.
        function automatic void do_sret();
            priv = mstatus_spp ? 2'b01 : 2'b00;
            mstatus_sie = mstatus_spie;
            mstatus_spie = 1;
            mstatus_spp = 0;
            mstatus_mprv = 0;
        endfunction

        // Applies the MRET state change; the caller jumps to mepc.
        function automatic void do_mret();
            mstatus_mie = mstatus_mpie;
            mstatus_mpie = 1;
            priv = mstatus_mpp;
            if(mstatus_mpp != 2'b11)
                mstatus_mprv = 0;
            mstatus_mpp = 2'b00;
        endfunction

        // Executes one instruction or takes a pending interrupt, and returns its commit record.
        function automatic iss_commit_t step(bit ext, bit tmr, bit sw, xlen_t csr_rdata, logic [63:0] mtime, bit sline = 0);
            iss_commit_t r;
            logic [31:0] in;
            logic [6:0]  op, f7;
            logic [2:0]  f3;
            int          rd, rs1, rs2;
            xlen_t       a, b, immI, immS, immB, immU, immJ, res, addr, t, old;
            bit          illegal, minstret_written, write_csr, csr_ok;
            int          shamt, size, irq, fetch_res, tr, len;
            logic [63:0] pa, pa_hi;
            int          lo_size;
            xlen_t       tv;
            logic [63:0] pa2, pa2_hi, fv;
            int          lo2;
            logic [15:0] parcel, parcel_hi;
            xlen_t       fault_va;
            logic [11:0] csr;

            irq_ext = ext;
            irq_tmr = tmr;
            irq_sw = sw;
            irq_sext = sline;
            dut_csr_rdata = csr_rdata;
            this.mtime = mtime;
            time_sync();

            r = '{default:0};
            r.pc = pc;
            fault_va = pc;
            len = 2;
            parcel = 16'h0;
            parcel_hi = 16'h0;
            fetch_res = translate(pc, 2, 2, priv, pa);
            if(fetch_res == TR_OK)
            begin
                parcel = fetch(pa);
                if(parcel[1:0] == 2'b11)
                begin
                    len = 4;
                    fault_va = pc + 2;
                    fetch_res = translate(fault_va, 2, 2, priv, pa);
                    if(fetch_res == TR_OK)
                        parcel_hi = fetch(pa);
                end
            end
            if(len == 4)
                in = {parcel_hi, parcel};
            else
                in = rvc_expand(parcel, XLEN);
            if(fetch_res != TR_OK)
                r.insn = 32'h0;
            else if(len == 4)
                r.insn = in;
            else
                r.insn = 32'(parcel);
            r.next_pc = pc + xlen_t'(len);
            minstret_written = 0;

            irq = irq_code(ext, tmr, sw, sline);
            if(irq >= 0)
            begin
                take_trap(r, 1, irq, '0);
                return r;
            end
            if(fetch_res != TR_OK)
            begin
                take_trap(r, 0, (fetch_res == TR_PAGE) ? 12 : 1, fault_va);
                return r;
            end

            if(in == 32'h0)
            begin
                take_trap(r, 0, 2, '0);
                return r;
            end

            op = in[6:0];
            f3 = in[14:12];
            f7 = in[31:25];
            rd = in[11:7];
            rs1 = in[19:15];
            rs2 = in[24:20];
            a = x[rs1];
            b = x[rs2];
            immI = sext(xlen_t'(in[31:20]), 12);
            immS = sext(xlen_t'({in[31:25], in[11:7]}), 12);
            immB = sext(xlen_t'({in[31], in[7], in[30:25], in[11:8], 1'b0}), 13);
            immU = sext32({in[31:12], 12'b0});
            immJ = sext(xlen_t'({in[31], in[19:12], in[20], in[30:21], 1'b0}), 21);
            illegal = 0;
            res = '0;

            // Dispatches on the major opcode to the instruction's execution.
            case(op)
                7'b0110111: begin
                                r.rd_we = 1;
                                res = immU;
                            end
                7'b0010111: begin
                                r.rd_we = 1;
                                res = pc + immU;
                            end
                7'b1101111: begin
                    t = pc + immJ;
                    r.rd_we = 1;
                    res = pc + xlen_t'(len);
                    r.next_pc = t;
                end
                7'b1100111: begin
                    if(f3 != 0)
                        illegal = 1;
                    else begin
                        t = (a + immI) & ~xlen_t'(1);
                        r.rd_we = 1;
                        res = pc + xlen_t'(len);
                        r.next_pc = t;
                    end
                end
                7'b1100011: begin
                    bit taken;
                    taken = 0;
                    // Evaluates the branch condition selected by funct3.
                    case(f3)
                        3'b000: taken = (a == b);
                        3'b001: taken = (a != b);
                        3'b100: taken = ($signed(a) <  $signed(b));
                        3'b101: taken = ($signed(a) >= $signed(b));
                        3'b110: taken = (a <  b);
                        3'b111: taken = (a >= b);
                        default: illegal = 1;
                    endcase
                    if(!illegal && taken)
                    begin
                        t = pc + immB;
                        r.next_pc = t;
                    end
                end
                7'b0000011: begin
                    addr = a + immI;
                    size = 1;
                    // Selects the access size from funct3 and rejects the RV64-only forms on RV32.
                    case(f3)
                        3'b000, 3'b100: size = 1;
                        3'b001, 3'b101: size = 2;
                        3'b010:         size = 4;
                        3'b110:         begin
                                            size = 4;
                                            if(!IS_RV64)
                                                illegal = 1;
                                        end
                        3'b011:         begin
                                            size = 8;
                                            if(!IS_RV64)
                                                illegal = 1;
                                        end
                        default:        illegal = 1;
                    endcase
                    if(!illegal)
                    begin
                        tr = translate_data(addr, size, 0, data_mode(), pa, pa_hi, lo_size, tv);
                        if(tr != TR_OK)
                        begin
                            take_trap(r, 0, (tr == TR_PAGE) ? 13 : 5, tv);
                            return r;
                        end
                        res = load_parts(pa, pa_hi, lo_size, size);
                        if(f3 == 3'b000)
                            res = sext(res, 8);
                        else if(f3 == 3'b001)
                            res = sext(res, 16);
                        else if(f3 == 3'b010)
                            res = sext(res, 32);
                        r.rd_we = 1;
                    end
                end
                7'b0100011: begin
                    addr = a + immS;
                    size = 1;
                    // Selects the store size from funct3 and rejects the RV64-only forms on RV32.
                    case(f3)
                        3'b000: size = 1;
                        3'b001: size = 2;
                        3'b010: size = 4;
                        3'b011: begin
                                    size = 8;
                                    if(!IS_RV64)
                                        illegal = 1;
                                end
                        default: illegal = 1;
                    endcase
                    if(!illegal)
                    begin
                        tr = translate_data(addr, size, 1, data_mode(), pa, pa_hi, lo_size, tv);
                        if(tr != TR_OK)
                        begin
                            take_trap(r, 0, (tr == TR_PAGE) ? 15 : 7, tv);
                            return r;
                        end
                        r.st_we = 1;
                        r.st_addr = addr;
                        r.st_size = size;
                        r.st_data = (size == XLEN/8) ? b : (b & ((xlen_t'(1) << (8*size)) - 1));
                        store_parts(pa, pa_hi, lo_size, size, b);
                    end
                end
                7'b0010011: begin
                    r.rd_we = 1;
                    shamt = IS_RV64 ? int'(in[25:20]) : int'(in[24:20]);
                    // Computes the register-immediate result selected by funct3.
                    case(f3)
                        3'b000: res = a + immI;
                        3'b010: res = ($signed(a) < $signed(immI)) ? 1 : 0;
                        3'b011: res = (a < immI) ? 1 : 0;
                        3'b100: res = a ^ immI;
                        3'b110: res = a | immI;
                        3'b111: res = a & immI;
                        3'b001: begin
                            if(IS_RV64 ? (in[31:26] != 0) : (in[31:25] != 0))
                                illegal = 1;
                            res = a << shamt;
                        end
                        3'b101: begin
                            if(IS_RV64 ? (in[31:26] == 6'b000000) : (in[31:25] == 7'b0000000))
                                res = a >> shamt;
                            else if(IS_RV64 ? (in[31:26] == 6'b010000) : (in[31:25] == 7'b0100000))
                                res = xlen_t'($signed(a) >>> shamt);
                            else
                                illegal = 1;
                        end
                    endcase
                end
                7'b0110011: begin
                    r.rd_we = 1;
                    if(f7 == 7'b0000000)
                        // Computes the register-register result selected by funct3 when funct7 is zero.
                        case(f3)
                            3'b000: res = a + b;
                            3'b001: res = a << b[$clog2(XLEN)-1:0];
                            3'b010: res = ($signed(a) < $signed(b)) ? 1 : 0;
                            3'b011: res = (a < b) ? 1 : 0;
                            3'b100: res = a ^ b;
                            3'b101: res = a >> b[$clog2(XLEN)-1:0];
                            3'b110: res = a | b;
                            3'b111: res = a & b;
                        endcase
                    else if(f7 == 7'b0100000)
                        // Computes the subtract and arithmetic shift results selected by funct3.
                        case(f3)
                            3'b000: res = a - b;
                            3'b101: res = xlen_t'($signed(a) >>> b[$clog2(XLEN)-1:0]);
                            default: illegal = 1;
                        endcase
                    else if(f7 == 7'b0000001)
                        res = mul_div(f3, a, b);
                    else
                        illegal = 1;
                end
                7'b0011011: begin
                    r.rd_we = 1;
                    if(!IS_RV64)
                        illegal = 1;
                    else
                        // Computes the 32-bit register-immediate result on RV64 selected by funct3.
                        case(f3)
                        3'b000: res = sext32(32'(a + immI));
                        3'b001: begin
                            if(in[31:25] != 0)
                                illegal = 1;
                            res = sext32(32'(a) << in[24:20]);
                        end
                        3'b101: begin
                            if(in[31:25] == 7'b0000000)
                                res = sext32(32'(a) >> in[24:20]);
                            else if(in[31:25] == 7'b0100000)
                                res = sext32(32'($signed(32'(a)) >>> in[24:20]));
                            else
                                illegal = 1;
                        end
                        default: illegal = 1;
                    endcase
                end
                7'b0111011: begin
                    r.rd_we = 1;
                    if(!IS_RV64)
                        illegal = 1;
                    else if(f7 == 7'b0000000)
                        // Computes the 32-bit register-register result selected by funct3 when funct7 is zero.
                        case(f3)
                            3'b000: res = sext32(32'(a + b));
                            3'b001: res = sext32(32'(a) << b[4:0]);
                            3'b101: res = sext32(32'(a) >> b[4:0]);
                            default: illegal = 1;
                        endcase
                    else if(f7 == 7'b0100000)
                        // Computes the 32-bit subtract and arithmetic shift results selected by funct3.
                        case(f3)
                            3'b000: res = sext32(32'(a - b));
                            3'b101: res = sext32(32'($signed(32'(a)) >>> b[4:0]));
                            default: illegal = 1;
                        endcase
                    else if(f7 == 7'b0000001)
                        // Computes the 32-bit M-extension result selected by funct3.
                        case(f3)
                            3'b000: res = sext32(32'(a * b));
                            3'b100, 3'b101, 3'b110, 3'b111: res = mul_div_w(f3, a[31:0], b[31:0]);
                            default: illegal = 1;
                        endcase
                    else illegal = 1;
                end
                7'b0101111: begin
                    if(!amo_execute(in, r, res))
                        illegal = 1;
                    else if(r.trap)
                        return r;
                end
                7'b0001111: begin
                    if(!(f3 inside {3'b000, 3'b001}))
                        illegal = 1;
                end
                7'b1110011: begin
                    csr = in[31:20];
                    if(f3 == 3'b000)
                    begin
                        if(f7 == 7'b0001001 && rd == 0)
                            illegal = (priv == 2'b00) || (priv == 2'b01 && mstatus_tvm);
                        else if(in[19:7] != 0)
                            illegal = 1;
                        else if(in[31:20] == 12'h000)
                        begin
                            take_trap(r, 0, ecall_code(), '0);
                            return r;
                        end
                        else if(in[31:20] == 12'h001)
                        begin
                            take_trap(r, 0, 3, '0);
                            return r;
                        end
                        else if(in[31:20] == 12'h302)
                        begin
                            if(sys_illegal(1, 0, 0))
                                illegal = 1;
                            else
                            begin
                                do_mret();
                                r.next_pc = mepc;
                            end
                        end
                        else if(in[31:20] == 12'h102)
                        begin
                            if(sys_illegal(0, 1, 0))
                                illegal = 1;
                            else
                            begin
                                do_sret();
                                r.next_pc = sepc;
                            end
                        end
                        else if(in[31:20] == 12'h105)
                            illegal = sys_illegal(0, 0, 1);
                        else
                            illegal = 1;
                    end
                    else if(f3 == 3'b100)
                        illegal = 1;
                    else
                    begin
                        xlen_t src, old_w;
                        csr_ok = csr_read(csr, old);
                        old_w = old;
                        if(csr == 12'h344)
                            old_w[9] = mip_seip_sw;
                        src = f3[2] ? xlen_t'(rs1) : a;
                        write_csr = (f3[1:0] == 2'b01) || (rs1 != 0);
                        if(!csr_ok)
                            illegal = 1;
                        else if(write_csr && (csr[11:10] == 2'b11))
                            illegal = 1;
                        else
                        begin
                            r.rd_we = 1;
                            res = old;
                            if(write_csr)
                                // Applies the CSR write, set or clear selected by funct3.
                                case(f3[1:0])
                                    2'b01: minstret_written = csr_write(csr, src);
                                    2'b10: minstret_written = csr_write(csr, old_w | src);
                                    2'b11: minstret_written = csr_write(csr, old_w & ~src);
                                endcase
                        end
                    end
                end
                7'b0000111: begin
                    illegal = (mstatus_fs == 2'b00) || !(f3 inside {3'b010, 3'b011});
                    if(!illegal)
                    begin
                        addr = a + immI;
                        if(f3 == 3'b010)
                        begin
                            tr = translate_data(addr, 4, 0, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 13 : 5, tv);
                                return r;
                            end
                            fv = nan_box(32'(load_parts(pa, pa_hi, lo_size, 4)));
                        end
                        else if(IS_RV64)
                        begin
                            tr = translate_data(addr, 8, 0, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 13 : 5, tv);
                                return r;
                            end
                            fv = 64'(load_parts(pa, pa_hi, lo_size, 8));
                        end
                        else
                        begin
                            if(addr[1:0] != 2'b00)
                            begin
                                take_trap(r, 0, 4, addr);
                                return r;
                            end
                            if(translate(addr, 4, 0, data_mode(), pa) == TR_OK && in_io(pa))
                            begin
                                take_trap(r, 0, 5, addr);
                                return r;
                            end
                            tr = translate_data(addr, 4, 0, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr == TR_OK)
                                tr = translate_data(addr + 4, 4, 0, data_mode(), pa2, pa2_hi, lo2, tv);
                            if(tr == TR_OK && in_io(pa2))
                                tr = TR_ACCESS;
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 13 : 5, tv);
                                return r;
                            end
                            fv = {32'(load_parts(pa2, pa2_hi, lo2, 4)), 32'(load_parts(pa, pa_hi, lo_size, 4))};
                        end
                        f[rd] = fv;
                        r.frd_we = 1;
                        r.frd = rd;
                        r.frd_val = fv;
                        mstatus_fs = 2'b11;
                    end
                end
                7'b0100111: begin
                    illegal = (mstatus_fs == 2'b00) || !(f3 inside {3'b010, 3'b011});
                    if(!illegal)
                    begin
                        addr = a + immS;
                        if(f3 == 3'b010)
                        begin
                            tr = translate_data(addr, 4, 1, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 15 : 7, tv);
                                return r;
                            end
                            r.st_size = 4;
                            r.st_data = 64'(f[rs2][31:0]);
                            store_parts(pa, pa_hi, lo_size, 4, xlen_t'(f[rs2][31:0]));
                        end
                        else if(IS_RV64)
                        begin
                            tr = translate_data(addr, 8, 1, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 15 : 7, tv);
                                return r;
                            end
                            r.st_size = 8;
                            r.st_data = f[rs2];
                            store_parts(pa, pa_hi, lo_size, 8, xlen_t'(f[rs2]));
                        end
                        else
                        begin
                            if(addr[1:0] != 2'b00)
                            begin
                                take_trap(r, 0, 6, addr);
                                return r;
                            end
                            if(translate(addr, 4, 1, data_mode(), pa) == TR_OK && in_io(pa))
                            begin
                                take_trap(r, 0, 7, addr);
                                return r;
                            end
                            tr = translate_data(addr, 4, 1, data_mode(), pa, pa_hi, lo_size, tv);
                            if(tr == TR_OK)
                                tr = translate_data(addr + 4, 4, 1, data_mode(), pa2, pa2_hi, lo2, tv);
                            if(tr == TR_OK && in_io(pa2))
                                tr = TR_ACCESS;
                            if(tr != TR_OK)
                            begin
                                take_trap(r, 0, (tr == TR_PAGE) ? 15 : 7, tv);
                                return r;
                            end
                            r.st_size = 8;
                            r.st_data = f[rs2];
                            store_parts(pa, pa_hi, lo_size, 4, xlen_t'(f[rs2][31:0]));
                            store_parts(pa2, pa2_hi, lo2, 4, xlen_t'(f[rs2][63:32]));
                        end
                        r.st_we = 1;
                        r.st_addr = addr;
                    end
                end
                7'b1010011, 7'b1000011, 7'b1000111, 7'b1001011, 7'b1001111: begin
                    illegal = (mstatus_fs == 2'b00) || !fp_execute(in, r, res);
                end
                default: illegal = 1;
            endcase

            if(illegal)
            begin
                take_trap(r, 0, 2, '0);
                return r;
            end

            if(r.rd_we)
            begin
                r.rd = rd;
                r.rd_val = (rd == 0) ? '0 : res;
                if(rd != 0)
                    x[rd] = res;
                else
                    r.rd_we = 0;
            end
            if(!minstret_written)
                minstret = minstret + 1;
            pc = r.next_pc;
            return r;
        endfunction

        // Executes the A extension (LR, SC and AMO) and returns 0 for an illegal encoding.
        function automatic bit amo_execute(logic [31:0] in, ref iss_commit_t r, ref xlen_t res);
            logic [4:0]  f5;
            logic [2:0]  f3;
            int          rs1, rs2, size, tr;
            bit          past_page;
            xlen_t       addr, src, mval, wval;
            logic [63:0] pa;

            f5 = in[31:27];
            f3 = in[14:12];
            rs1 = in[19:15];
            rs2 = in[24:20];
            if(f3 == 3'b010)
                size = 4;
            else if(f3 == 3'b011 && IS_RV64)
                size = 8;
            else
                return 0;
            if(!(f5 inside {5'b00000, 5'b00001, 5'b00010, 5'b00011, 5'b00100, 5'b01000,
                            5'b01100, 5'b10000, 5'b10100, 5'b11000, 5'b11100}))
                return 0;
            if(f5 == 5'b00010 && rs2 != 0)
                return 0;

            addr = x[rs1];
            past_page = int'(addr[11:0]) + size > 4096;
            tr = translate(addr, past_page ? 4096 - int'(addr[11:0]) : size, int'(f5 != 5'b00010), data_mode(), pa, 1'b1);
            if((addr & xlen_t'(size - 1)) != 0)
            begin
                if(tr == TR_PAGE || (past_page && tr == TR_OK))
                    take_trap(r, 0, (f5 == 5'b00010) ? 4 : 6, addr);
                else
                    take_trap(r, 0, (f5 == 5'b00010) ? 5 : 7, addr);
                return 1;
            end
            if(tr != TR_OK)
            begin
                if(f5 == 5'b00010)
                    take_trap(r, 0, (tr == TR_PAGE) ? 13 : 5, addr);
                else
                    take_trap(r, 0, (tr == TR_PAGE) ? 15 : 7, addr);
                return 1;
            end

            src = x[rs2];
            mval = load(pa, size);
            if(size == 4)
            begin
                mval = sext(mval, 32);
                src = sext(src, 32);
            end
            r.rd_we = 1;
            // Computes the memory result selected by the AMO funct5.
            case(f5)
                5'b00010: begin
                    res = mval;
                    res_valid = 1;
                    res_addr = pa;
                    return 1;
                end
                5'b00011: begin
                    res = (res_valid && (res_addr == pa)) ? '0 : xlen_t'(1);
                    if(res == 0)
                    begin
                        r.st_we = 1;
                        r.st_addr = addr;
                        r.st_size = size;
                        r.st_data = (size == XLEN/8) ? src : (src & ((xlen_t'(1) << (8*size)) - 1));
                        store(pa, size, src);
                    end
                    res_valid = 0;
                    return 1;
                end
                5'b00001: wval = src;
                5'b00000: wval = mval + src;
                5'b00100: wval = mval ^ src;
                5'b01100: wval = mval & src;
                5'b01000: wval = mval | src;
                5'b10000: wval = ($signed(mval) < $signed(src)) ? mval : src;
                5'b10100: wval = ($signed(mval) > $signed(src)) ? mval : src;
                5'b11000: wval = (size == 4) ? ((mval[31:0] < src[31:0]) ? mval : src)
                                             : ((mval < src) ? mval : src);
                default:  wval = (size == 4) ? ((mval[31:0] > src[31:0]) ? mval : src)
                                             : ((mval > src) ? mval : src);
            endcase
            res = mval;
            r.st_we = 1;
            r.st_addr = addr;
            r.st_size = size;
            r.st_data = (size == XLEN/8) ? wval : (wval & ((xlen_t'(1) << (8*size)) - 1));
            store(pa, size, wval);
            return 1;
        endfunction

        // Computes the M-extension result for funct3 at XLEN width.
        function automatic xlen_t mul_div(logic [2:0] f3, xlen_t a, xlen_t b);
            logic signed [2*XLEN-1:0] p;
            xlen_t most_neg = xlen_t'(1) << (XLEN-1);
            // Selects the multiply or divide result by funct3.
            case(f3)
                3'b000: return a * b;
                3'b001: begin
                            p = $signed({{XLEN{a[XLEN-1]}}, a}) * $signed({{XLEN{b[XLEN-1]}}, b});
                            return p[2*XLEN-1:XLEN];
                        end
                3'b010: begin
                            p = $signed({{XLEN{a[XLEN-1]}}, a}) * $signed({{XLEN{1'b0}}, b});
                            return p[2*XLEN-1:XLEN];
                        end
                3'b011: begin
                            p = {{XLEN{1'b0}}, a} * {{XLEN{1'b0}}, b};
                            return p[2*XLEN-1:XLEN];
                        end
                3'b100: begin
                    if(b == 0)
                        return '1;
                    if(a == most_neg && b == '1)
                        return most_neg;
                    return xlen_t'($signed(a) / $signed(b));
                end
                3'b101: return (b == 0) ? '1 : a / b;
                3'b110: begin
                    if(b == 0)
                        return a;
                    if(a == most_neg && b == '1)
                        return '0;
                    return xlen_t'($signed(a) % $signed(b));
                end
                3'b111: return (b == 0) ? a : a % b;
            endcase
            return '0;
        endfunction

        // Computes the RV64M word divide and remainder results, sign-extended.
        function automatic xlen_t mul_div_w(logic [2:0] f3, logic [31:0] a, logic [31:0] b);
            // Selects the word divide or remainder result by funct3.
            case(f3)
                3'b100: begin
                    if(b == 0)
                        return '1;
                    if(a == 32'h8000_0000 && b == 32'hFFFF_FFFF)
                        return sext32(a);
                    return sext32(32'($signed(a) / $signed(b)));
                end
                3'b101: return (b == 0) ? '1 : sext32(a / b);
                3'b110: begin
                    if(b == 0)
                        return sext32(a);
                    if(a == 32'h8000_0000 && b == 32'hFFFF_FFFF)
                        return '0;
                    return sext32(32'($signed(a) % $signed(b)));
                end
                3'b111: return (b == 0) ? sext32(a) : sext32(a % b);
            endcase
            return '0;
        endfunction

        // Executes an OP-FP or FMA instruction in format S or D (Unpriv ch. 21, 22) and returns 0 for an illegal encoding.
        function automatic bit fp_execute(logic [31:0] in, ref iss_commit_t r, ref xlen_t res);
            logic [4:0]  f5;
            logic [1:0]  fmt;
            logic [2:0]  f3;
            int          rd, rs1, rs2;
            logic [63:0] fa, fb, fc, v, ires;
            fflags_t     ff;
            round_mode_t rm;
            bit          uses_rm, to_fp, fma, raw_a, src_d;
            flp_t        fm;
            fpu_operation_t fop;

            f5 = in[31:27];
            fmt = in[26:25];
            f3 = in[14:12];
            rd = in[11:7];
            rs1 = in[19:15];
            rs2 = in[24:20];
            if(fmt[1])
                return 0;
            fm = fmt[0] ? DOUBLE : SINGLE;
            src_d = fmt[0];
            raw_a = 0;
            uses_rm = 0;
            to_fp = 0;
            fma = (in[6:4] == 3'b100);
            fop = NOOPERATION;
            if(fma)
            begin
                uses_rm = 1;
                to_fp = 1;
                // Selects the fused multiply-add operation by opcode bits.
                case(in[3:2])
                    2'b00:   fop = FMADD_S;
                    2'b01:   fop = FMSUB_S;
                    2'b10:   fop = FNMSUB_S;
                    default: fop = FNMADD_S;
                endcase
            end
            else
            // Selects the OP-FP operation by funct5.
            case(f5)
                5'b00000: begin
                              fop = FADD_S;
                              uses_rm = 1;
                              to_fp = 1;
                          end
                5'b00001: begin
                              fop = FSUB_S;
                              uses_rm = 1;
                              to_fp = 1;
                          end
                5'b00010: begin
                              fop = FMUL_S;
                              uses_rm = 1;
                              to_fp = 1;
                          end
                5'b00011: begin
                              fop = FDIV_S;
                              uses_rm = 1;
                              to_fp = 1;
                          end
                5'b01011: begin
                              if(rs2 != 0)
                                  return 0;
                              fop = FSQRT_S;
                              uses_rm = 1;
                              to_fp = 1;
                          end
                5'b00100: begin
                              to_fp = 1;
                              // Selects the sign-injection operation by funct3.
                              case(f3)
                                  3'b000:  fop = FSGNJ_S;
                                  3'b001:  fop = FSGNJN_S;
                                  3'b010:  fop = FSGNJX_S;
                                  default: return 0;
                              endcase
                          end
                5'b00101: begin
                              to_fp = 1;
                              // Selects the min or max operation by funct3.
                              case(f3)
                                  3'b000:  fop = FMIN_S;
                                  3'b001:  fop = FMAX_S;
                                  default: return 0;
                              endcase
                          end
                5'b01000: begin
                              uses_rm = 1;
                              to_fp = 1;
                              if(!fmt[0] && rs2 == 1)
                              begin
                                  fop = FCVT_S_D;
                                  src_d = 1;
                              end
                              else if(fmt[0] && rs2 == 0)
                              begin
                                  fop = FCVT_D_S;
                                  src_d = 0;
                              end
                              else
                                  return 0;
                          end
                5'b11000: begin
                              uses_rm = 1;
                              // Selects the float-to-integer conversion by rs2.
                              case(rs2)
                                  0:       fop = FCVT_W_S;
                                  1:       fop = FCVT_WU_S;
                                  2:       fop = FCVT_L_S;
                                  3:       fop = FCVT_LU_S;
                                  default: return 0;
                              endcase
                          end
                5'b11100: begin
                              if(rs2 != 0)
                                  return 0;
                              // Selects the move or classify operation by funct3.
                              case(f3)
                                  3'b000:  begin
                                               fop = FMV_X_S;
                                               raw_a = 1;
                                               if(fmt[0] && !IS_RV64)
                                                   return 0;
                                           end
                                  3'b001:  fop = FCLASS_S;
                                  default: return 0;
                              endcase
                          end
                5'b10100: begin
                              // Selects the compare operation by funct3.
                              case(f3)
                                  3'b010:  fop = FEQ_S;
                                  3'b001:  fop = FLT_S;
                                  3'b000:  fop = FLE_S;
                                  default: return 0;
                              endcase
                          end
                5'b11010: begin
                              uses_rm = 1;
                              to_fp = 1;
                              // Selects the integer-to-float conversion by rs2.
                              case(rs2)
                                  0:       fop = FCVT_S_W;
                                  1:       fop = FCVT_S_WU;
                                  2:       fop = FCVT_S_L;
                                  3:       fop = FCVT_S_LU;
                                  default: return 0;
                              endcase
                          end
                5'b11110: begin
                              if(rs2 != 0 || f3 != 0)
                                  return 0;
                              if(fmt[0] && !IS_RV64)
                                  return 0;
                              to_fp = 1;
                              fop = FMV_S_X;
                          end
                default: return 0;
            endcase

            if(!IS_RV64 && fop inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU})
                return 0;

            rm = round_mode_t'(f3);
            if(uses_rm)
            begin
                if(f3 == 3'b101 || f3 == 3'b110)
                    return 0;
                if(f3 == 3'b111)
                begin
                    if(frm > 3'b100)
                        return 0;
                    rm = round_mode_t'(frm);
                end
            end

            if(raw_a || src_d)
                fa = f[rs1];
            else
                fa = 64'(nan_unbox(f[rs1]));
            if(src_d)
            begin
                fb = f[rs2];
                fc = f[in[31:27]];
            end
            else
            begin
                fb = 64'(nan_unbox(f[rs2]));
                fc = 64'(nan_unbox(f[in[31:27]]));
            end
            ires = '0;
            if(fop == FCVT_S_D)
                v = fcvt_s_d(fa, rm, ff);
            else if(fop == FCVT_D_S)
                v = fcvt_d_s(fa, rm, ff);
            else
                flp_ref_compute_fmt(fm, fop, rm, fa, fb, fc, 64'(x[rs1]), ff, v, ires);
            fflags = fflags | 5'(ff);
            if(to_fp)
            begin
                if(fm == SINGLE)
                    v = nan_box(v[31:0]);
                r.frd_we = 1;
                r.frd = rd;
                r.frd_val = v;
                f[rd] = v;
            end
            else
            begin
                r.rd_we = 1;
                res = xlen_t'(ires);
            end
            if(to_fp || (ff != '0))
                mstatus_fs = 2'b11;
            return 1;
        endfunction

    endclass:riscv_iss

endpackage:riscv_iss_pkg
