// =============================================================================
// pma.sv
// -----------------------------------------------------------------------------
// Physical memory attribute checker (Priv §3.6). One combinational lookup of
// the platform map MAP (shared_pkg pma_map_t): main memory, an optional boot
// ROM and an optional I/O window. Every address outside them does not exist.
// The bench map is today's single RAM at 0; the SoC passes the
// QEMU-virt map (VIRT_MAP). Lookup order: I/O, then ROM, then memory, so an
// I/O window may overlap memory (mem_top uses that).
//
// Responsibilities:
//   - Exists: some region claims the address (else access fault, §3.6)
//   - Cacheable / Executable: memory and ROM (I/O is uncached, not executable)
//   - Writable: memory and I/O (the ROM is read-only)
//   - AmoOk: memory only (I/O is AMONone and RsrvNone, §3.6.3.1-§3.6.3.2)
// =============================================================================
import shared_pkg::*;

module pma
#(
    parameter int       PA_W = 34,                // Physical address width checked
    parameter pma_map_t MAP  = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                 IoBase: 64'h0, IoLimit: 64'h0}   // Platform map (bench: one 128 KiB RAM at 0)
)
(
    // ─── Address ──────────────────────────────────────────────────────────────
    input  logic [PA_W-1:0] PAddr,                // Physical address of the access

    // ─── Attributes ───────────────────────────────────────────────────────────
    output logic            Exists,               // Some region claims PAddr
    output logic            Cacheable,            // Memory or ROM
    output logic            Executable,           // Memory or ROM
    output logic            Writable,             // Memory or I/O
    output logic            AmoOk                 // Memory: AMO, LR and SC allowed
);

    logic [63:0] Addr;                            // PAddr zero-extended to the map width
    logic        InIo;                            // Inside the I/O window
    logic        InRom;                           // Inside the boot ROM
    logic        InMem;                           // Inside main memory

    always_comb
    begin
        Addr       = 64'(PAddr);
        InIo       = (MAP.IoBase != MAP.IoLimit) && (Addr >= MAP.IoBase) && (Addr < MAP.IoLimit);
        InRom      = !InIo && (MAP.RomLog2 != '0) && ((Addr >> MAP.RomLog2) == (MAP.RomBase >> MAP.RomLog2));
        InMem      = !InIo && !InRom && ((Addr >> MAP.MemLog2) == (MAP.MemBase >> MAP.MemLog2));
        Exists     = InIo || InRom || InMem;
        Cacheable  = InRom || InMem;
        Executable = InRom || InMem;
        Writable   = InIo || InMem;
        AmoOk      = InMem;
    end

endmodule
