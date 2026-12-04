// =============================================================================
// mem_interface.sv
// -----------------------------------------------------------------------------
// Memory stage verification interface for RISC-V processor.
//
// The DUT's AXI4 master (cache refill / write-back) is NOT modelled here any
// more - it is driven end-to-end by a real data_memory AXI slave instantiated
// in mem_top, and checked structurally by the bound AXI_Assertions module.
// This interface only carries the *M pipeline inputs, the *W pipeline outputs,
// and the CacheHitM stall response.
//
//   - mem_top drives StallW = !CacheHitM (the hazard-unit contract: any miss
//     freezes the pipeline), and drv2intf holds the *M inputs while StallW.
//   - intf2mon samples the *M inputs, the *W outputs, and CacheHitM so the
//     predictor can gate its single-cycle golden model on the hit response.
//   - Sv32: satp.MODE/SUM/MXR/TLBFlush are driven with the *M inputs (a flush
//     is one cycle, when the item enters MEM; on RV32 only a flush item
//     changes PmpCfg); SatpPpn is the mem_test root
//     table; the ITLB request (ITLBMissF, VAddrI, FaultClearI) comes from the
//     ITLB stand-in in mem_top. The walker outputs are sampled.
// =============================================================================
import shared_pkg::*;
import mem_item_pkg::*;
interface mem_interface
(
    input bit clk
);

    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT input signals (*M) ──────────────────────────────────────────────
    logic rst;
    priv_mode_t DataMode;
    logic        [7:0]                  PmpCfg       [PMP_ENTRIES];
    logic        [PMP_ADDR_W-1:0]       PmpAddr      [PMP_ENTRIES];
    logic                               ValidM;
    logic                               TrapPendingM;
    logic                               MemReadM;
    logic signed [FINAL_DATA_WIDTH-1:0] ALUOutM;
    logic signed [FINAL_DATA_WIDTH-1:0] WriteDataM;
    logic        [FINAL_DATA_WIDTH-1:0] PCPlus4M;
    gpr_t RdM;
    logic [2:0]                  funct3M;
    logic                        RegWriteM;
    logic [FINAL_DATA_WIDTH-1:0] CsrOutM;
    selector_t SelectorM;
    logic MemWriteM;
    fpr_t RdFM;
    logic                       OverflowM;
    logic                       UnderflowM;
    logic                       NaNM;
    logic                       InfM;
    logic                       ZeroM;
    logic                       InvalidDivM;
    logic [FINAL_FLP_WIDTH-1:0] FPUOutM;
    move_operation_t MoveOperationM;
    logic FPURegWriteM;
    logic AmoM;
    amo_op_t AmoOpM;
    vm_mode_t SatpMode;
    logic [MMU_ASID_W-1:0]       SatpAsid;
    logic [MMU_PPN_W-1:0]        SatpPpn;
    logic                        MStatusSUM;
    logic                        MStatusMXR;
    logic                        TLBFlush;
    logic                        TLBFlushAnyVA, TLBFlushAnyAsid;
    logic [MMU_VPN_W-1:0]        TLBFlushVPN;
    logic [MMU_ASID_W-1:0]       TLBFlushAsid;
    logic                        FenceIM;   // driven by mem_top
    logic                        ITLBMissF; // ITLB stand-in (mem_top)
    logic [FINAL_DATA_WIDTH-1:0] VAddrI;
    logic                        FaultClearI;

    // ─── Walker outputs (DUT) ────────────────────────────────────────────────
    logic                  PTWBusy;
    // Coverage view of the DTLB / walker (tied by mem_top, never compared)
    logic                  DTLBHit, DTLBVAFault, PtePmpFault;
    logic                  IoM, UncachedM, UcDone; // coverage taps: M access targets I/O, goes to the uncached port, port Done
    logic [2:0]            HitLevel, HitClass;
    logic                  ITLBWaitF;
    logic                  RefillI;
    logic [MMU_VPN_W-1:0]  RefillVPN;
    logic [MMU_PPN_W-1:0]  RefillPPN;
    logic [2:0]            RefillLevel;
    logic [6:0]            RefillFlags;            // {G, D, A, U, X, W, R}
    logic [MMU_ASID_W-1:0] RefillAsid;
    logic                  FaultI;
    logic                  FaultAccI;

    // ─── Cache hit response (DUT output) and the stall it causes ────────────
    logic CacheHitM;
    logic DataExcM; // PMP or RAM access fault (DUT output)
    exc_cause_t DataExcCauseM;
    logic FlushW;
    logic StallW; // hazard-unit contract, driven by mem_top

    // ─── DUT output signals (*W) ─────────────────────────────────────────────
    logic                               ValidW;
    logic signed [FINAL_DATA_WIDTH-1:0] ReadDataW;
    gpr_t RdW;
    logic RegWriteW;
    selector_t SelectorW;
    logic        [FINAL_DATA_WIDTH-1:0] PCPlus4W;
    logic        [FINAL_DATA_WIDTH-1:0] CsrOutW;
    logic signed [FINAL_DATA_WIDTH-1:0] ALUOutW;
    fpr_t RdFW;
    logic                       OverflowW;
    logic                       UnderflowW;
    logic                       NaNW;
    logic                       InfW;
    logic                       ZeroW;
    logic                       InvalidDivW;
    logic [FINAL_FLP_WIDTH-1:0] FPUOutW;
    move_operation_t MoveOperationW;
    logic FPURegWriteW;

    //For clocking block the input output signal direction is with respect to the testbench not the design
    clocking mck @(posedge clk);
        default input #1step output #CLK;

        output rst;
        output DataMode, PmpCfg, PmpAddr;
        output ValidM;
        output TrapPendingM;
        output MemReadM;
        output ALUOutM;
        output WriteDataM;
        output PCPlus4M;
        output RdM;
        output funct3M;
        output RegWriteM;
        output CsrOutM;
        output SelectorM;
        output MemWriteM;
        output RdFM;
        output OverflowM;
        output UnderflowM;
        output NaNM;
        output InfM;
        output ZeroM;
        output InvalidDivM;
        output FPUOutM;
        output MoveOperationM;
        output FPURegWriteM;
        output AmoM;
        output AmoOpM;
        output SatpMode, SatpAsid, SatpPpn, MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid, TLBFlushVPN, TLBFlushAsid;

        input CacheHitM;
        input DataExcM;
        input DataExcCauseM;
        input ValidW;
        input ReadDataW;
        input RdW;
        input RegWriteW;
        input SelectorW;
        input PCPlus4W;
        input CsrOutW;
        input ALUOutW;
        input RdFW;
        input OverflowW;
        input UnderflowW;
        input NaNW;
        input InfW;
        input ZeroW;
        input InvalidDivW;
        input FPUOutW;
        input MoveOperationW;
        input FPURegWriteW;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;

        input rst;
        input DataMode, PmpCfg, PmpAddr;
        input ValidM;
        input TrapPendingM;
        input FlushW;
        input MemReadM;
        input StallW;
        input ALUOutM;
        input WriteDataM;
        input PCPlus4M;
        input RdM;
        input funct3M;
        input RegWriteM;
        input CsrOutM;
        input SelectorM;
        input MemWriteM;
        input RdFM;
        input OverflowM;
        input UnderflowM;
        input NaNM;
        input InfM;
        input ZeroM;
        input InvalidDivM;
        input FPUOutM;
        input MoveOperationM;
        input FPURegWriteM;
        input AmoM;
        input AmoOpM;
        input SatpMode, SatpAsid, SatpPpn, MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid, TLBFlushVPN, TLBFlushAsid, FenceIM;
        input ITLBMissF, VAddrI, FaultClearI;
        input PTWBusy, DTLBHit, DTLBVAFault, PtePmpFault, IoM, UncachedM, UcDone, HitLevel, HitClass, ITLBWaitF, RefillI, RefillVPN, RefillPPN, RefillLevel, RefillFlags, RefillAsid, FaultI, FaultAccI;

        input CacheHitM;
        input DataExcM;
        input DataExcCauseM;
        input ValidW;
        input ReadDataW;
        input RdW;
        input RegWriteW;
        input SelectorW;
        input PCPlus4W;
        input CsrOutW;
        input ALUOutW;
        input RdFW;
        input OverflowW;
        input UnderflowW;
        input NaNW;
        input InfW;
        input ZeroW;
        input InvalidDivW;
        input FPUOutW;
        input MoveOperationW;
        input FPURegWriteW;

    endclocking:pck

    task initialize;
        rst = 0;
        DataMode <= MachineMode;
        PmpCfg <= '{0:8'h1f, default:'0};
        PmpAddr <= '{0:'1, default:'0};
        ValidM <= 0;
        TrapPendingM <= 0;
        MemReadM <= 0;
        ALUOutM <= 0;
        WriteDataM <= 0;
        PCPlus4M <= 0;
        RdM <= zero;
        funct3M <= 0;
        RegWriteM <= 0;
        CsrOutM <= 0;
        SelectorM <= ALUToReg;
        MemWriteM <= 0;
        RdFM <= f0;
        OverflowM <= 0;
        UnderflowM <= 0;
        NaNM <= 0;
        InfM <= 0;
        ZeroM <= 0;
        InvalidDivM <= 0;
        FPUOutM <= 0;
        MoveOperationM <= FPUToFPU;
        FPURegWriteM <= 0;
        AmoM <= 0;
        AmoOpM <= AMO_ADD;
        SatpMode <= Bare;
        SatpAsid <= 0;
        SatpPpn <= table_ppn(0);
        TLBFlushAnyVA <= 0;
        TLBFlushAnyAsid <= 0;
        TLBFlushVPN <= 0;
        TLBFlushAsid <= 0;
        MStatusSUM <= 0;
        MStatusMXR <= 0;
        TLBFlush <= 0;

        repeat(5)
        begin
            @(mck);
        end
        rst = 1;
    endtask:initialize

    // ─── Driver to interface (BFM) ───────────────────────────────────────────
    // Accept fresh stimulus only when MEM advances (StallW == 0). On a cache
    // miss the *M inputs are HELD so the address/control freeze for the whole
    // refill, exactly like the upstream pipeline stall.
    task drv2intf (mem_item drv);
        @(mck);
        rst <= drv.rst;
        if(!pck.StallW)
        begin
            mck.ValidM <= drv.ValidM;
            mck.DataMode <= drv.DataMode;
            // A PMP write and a satp MODE change come with a full flush: the DTLB keeps a translation whose PTE reads passed the old PMP, and the PTEs a
            // walk reads depend on the mode
            if (drv.TLBFlush && drv.TLBFlushAnyVA && drv.TLBFlushAnyAsid)
            begin
                mck.PmpCfg <= drv.PmpCfg;
                mck.PmpAddr <= drv.PmpAddr;
                mck.SatpMode <= drv.SatpMode;
                mck.SatpPpn <= table_ppn((vm_levels(drv.SatpMode) > 0) ? vm_levels(drv.SatpMode) - 1 : 0);   // root of the mode
            end
            mck.TrapPendingM <= drv.TrapPendingM;
            mck.MemReadM <= drv.MemReadM;
            mck.ALUOutM <= drv.ALUOutM;
            mck.WriteDataM <= drv.WriteDataM;
            mck.PCPlus4M <= drv.PCPlus4M;
            mck.RdM <= drv.RdM;
            mck.funct3M <= drv.funct3M;
            mck.RegWriteM <= drv.RegWriteM;
            mck.CsrOutM <= drv.CsrOutM;
            mck.SelectorM <= drv.SelectorM;
            mck.MemWriteM <= drv.MemWriteM;
            mck.RdFM <= drv.RdFM;
            mck.OverflowM <= drv.OverflowM;
            mck.UnderflowM <= drv.UnderflowM;
            mck.NaNM <= drv.NaNM;
            mck.InfM <= drv.InfM;
            mck.ZeroM <= drv.ZeroM;
            mck.InvalidDivM <= drv.InvalidDivM;
            mck.FPUOutM <= drv.FPUOutM;
            mck.MoveOperationM <= drv.MoveOperationM;
            mck.FPURegWriteM <= drv.FPURegWriteM;
            mck.AmoM <= drv.AmoM;
            mck.AmoOpM <= drv.AmoOpM;
            mck.SatpAsid <= drv.SatpAsid;
            mck.MStatusSUM <= drv.MStatusSUM;
            mck.MStatusMXR <= drv.MStatusMXR;
            mck.TLBFlush <= drv.TLBFlush;
            mck.TLBFlushAnyVA <= drv.TLBFlushAnyVA;
            mck.TLBFlushAnyAsid <= drv.TLBFlushAnyAsid;
            mck.TLBFlushVPN <= drv.TLBFlushVPN;
            mck.TLBFlushAsid <= drv.TLBFlushAsid;
        end
        else
        begin
            mck.TLBFlush <= 0;             // StallW: hold the other *M inputs; a flush lasts one cycle
        end
    endtask:drv2intf


    task intf2mon (mem_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.DataMode = pck.DataMode;
        mon.PmpCfg = pck.PmpCfg;
        mon.PmpAddr = pck.PmpAddr;
        mon.ValidM = pck.ValidM;
        mon.TrapPendingM = pck.TrapPendingM;
        mon.FlushW = pck.FlushW;
        mon.MemReadM = pck.MemReadM;
        mon.StallW = pck.StallW;
        mon.ALUOutM = pck.ALUOutM;
        mon.WriteDataM = pck.WriteDataM;
        mon.PCPlus4M = pck.PCPlus4M;
        mon.RdM = pck.RdM;
        mon.funct3M = pck.funct3M;
        mon.RegWriteM = pck.RegWriteM;
        mon.CsrOutM = pck.CsrOutM;
        mon.SelectorM = pck.SelectorM;
        mon.MemWriteM = pck.MemWriteM;
        mon.RdFM = pck.RdFM;
        mon.OverflowM = pck.OverflowM;
        mon.UnderflowM = pck.UnderflowM;
        mon.NaNM = pck.NaNM;
        mon.InfM = pck.InfM;
        mon.ZeroM = pck.ZeroM;
        mon.InvalidDivM = pck.InvalidDivM;
        mon.FPUOutM = pck.FPUOutM;
        mon.MoveOperationM = pck.MoveOperationM;
        mon.FPURegWriteM = pck.FPURegWriteM;
        mon.AmoM = pck.AmoM;
        mon.AmoOpM = pck.AmoOpM;
        mon.SatpMode = pck.SatpMode;
        mon.SatpAsid = pck.SatpAsid;
        mon.SatpPpn = pck.SatpPpn;
        mon.MStatusSUM = pck.MStatusSUM;
        mon.MStatusMXR = pck.MStatusMXR;
        mon.TLBFlush = pck.TLBFlush;
        mon.TLBFlushAnyVA = pck.TLBFlushAnyVA;
        mon.TLBFlushAnyAsid = pck.TLBFlushAnyAsid;
        mon.TLBFlushVPN = pck.TLBFlushVPN;
        mon.TLBFlushAsid = pck.TLBFlushAsid;
        mon.FenceIM = pck.FenceIM;
        mon.ITLBMissF = pck.ITLBMissF;
        mon.VAddrI = pck.VAddrI;
        mon.FaultClearI = pck.FaultClearI;
        mon.PTWBusy = pck.PTWBusy;
        mon.ITLBWaitF = pck.ITLBWaitF;
        mon.RefillI = pck.RefillI;
        mon.RefillVPN = pck.RefillVPN;
        mon.RefillPPN = pck.RefillPPN;
        mon.DTLBHit = pck.DTLBHit;
        mon.DTLBVAFault = pck.DTLBVAFault;
        mon.PtePmpFault = pck.PtePmpFault;
        mon.IoM = pck.IoM;
        mon.UncachedM = pck.UncachedM;
        mon.UcDone = pck.UcDone;
        mon.HitLevel = pck.HitLevel;
        mon.HitClass = pck.HitClass;
        mon.RefillLevel = pck.RefillLevel;
        mon.RefillAsid = pck.RefillAsid;
        mon.RefillFlags = pck.RefillFlags;
        mon.FaultI = pck.FaultI;
        mon.FaultAccI = pck.FaultAccI;

        mon.CacheHitM = pck.CacheHitM;
        mon.DataExcM = pck.DataExcM;
        mon.DataExcCauseM = pck.DataExcCauseM;
        mon.ValidW = pck.ValidW;
        mon.ReadDataW = pck.ReadDataW;
        mon.RdW = pck.RdW;
        mon.RegWriteW = pck.RegWriteW;
        mon.SelectorW = pck.SelectorW;
        mon.PCPlus4W = pck.PCPlus4W;
        mon.CsrOutW = pck.CsrOutW;
        mon.ALUOutW = pck.ALUOutW;
        mon.RdFW = pck.RdFW;
        mon.OverflowW = pck.OverflowW;
        mon.UnderflowW = pck.UnderflowW;
        mon.NaNW = pck.NaNW;
        mon.InfW = pck.InfW;
        mon.ZeroW = pck.ZeroW;
        mon.InvalidDivW = pck.InvalidDivW;
        mon.FPUOutW = pck.FPUOutW;
        mon.MoveOperationW = pck.MoveOperationW;
        mon.FPURegWriteW = pck.FPURegWriteW;
    endtask:intf2mon

    modport RISC (clocking pck);
endinterface: mem_interface
