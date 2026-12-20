import shared_pkg::*;

// Instantiated in fetch_stage as FetchPma and in memory_stage as DataPma.
module pma
#(
    parameter int       PA_W = 34,
    parameter pma_map_t MAP  = '{MemBase: 64'h0, MemLog2: 6'd17, RomBase: 64'h0, RomLog2: 6'd0,
                                 IoBase: 64'h0, IoLimit: 64'h0}
)
(
    input  logic [PA_W-1:0] PAddr,

    output logic            Exists,
    output logic            Cacheable,
    output logic            Executable,
    output logic            Writable,
    output logic            AmoOk
);

    logic [63:0] Addr;
    logic        InIo;
    logic        InRom;
    logic        InMem;

    // Classifies the physical address as I/O, ROM or memory and derives its existence, cacheability, executability, writability and AMO support.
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
