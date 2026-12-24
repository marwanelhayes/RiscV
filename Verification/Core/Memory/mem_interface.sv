import shared_pkg::*;
import mem_item_pkg::*;
// Instantiated in mem_top as intf and in memory_wr as mem_intf.
interface mem_interface
(
    input bit clk
);

    localparam CLK = (CLK_PERIOD/5.0);

    logic rst;
    priv_mode_t DataMode;
    logic [7:0] PmpCfg [PMP_ENTRIES];
    logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
    logic ValidM;
    logic TrapPendingM;
    logic MemReadM;
    logic signed [FINAL_DATA_WIDTH-1:0] ALUOutM;
    logic signed [FINAL_DATA_WIDTH-1:0] WriteDataM;
    logic [FINAL_DATA_WIDTH-1:0] PCPlus4M;
    gpr_t RdM;
    logic [2:0] funct3M;
    logic RegWriteM;
    logic [FINAL_DATA_WIDTH-1:0] CsrOutM;
    selector_t SelectorM;
    logic MemWriteM;
    fpr_t RdFM;
    logic [FINAL_FLP_WIDTH-1:0] FPUOutM;
    logic [FINAL_FLP_WIDTH-1:0] FpStoreDataM;
    move_operation_t MoveOperationM;
    logic FPURegWriteM;
    logic FpLoadM;
    logic AmoM;
    amo_op_t AmoOpM;
    vm_mode_t SatpMode;
    logic [MMU_ASID_W-1:0] SatpAsid;
    logic [MMU_PPN_W-1:0] SatpPpn;
    logic MStatusSUM;
    logic MStatusMXR;
    logic TLBFlush;
    logic TLBFlushAnyVA, TLBFlushAnyAsid;
    logic [MMU_VPN_W-1:0] TLBFlushVPN;
    logic [MMU_ASID_W-1:0] TLBFlushAsid;
    logic FenceIM;
    logic FenceReq;
    axi_resp_t InjResp;
    logic [63:0] InjLo, InjHi;
    logic [1:0] AxiReq;
    logic [6:0] Busy;
    int         CacheWays;
    logic ITLBMissF;
    logic [FINAL_DATA_WIDTH-1:0] VAddrI;
    logic FaultClearI;

    logic PTWBusy;
    logic DTLBHit, DTLBVAFault, PtePmpFault;
    logic IoM, UncachedM, UcDone;
    logic [2:0] HitLevel, HitClass;
    logic ITLBWaitF;
    logic RefillI;
    logic [MMU_VPN_W-1:0] RefillVPN;
    logic [MMU_PPN_W-1:0] RefillPPN;
    logic [2:0] RefillLevel;
    logic [6:0] RefillFlags;
    logic [MMU_ASID_W-1:0] RefillAsid;
    logic FaultI;
    logic FaultAccI;

    logic CacheHitM;
    logic CacheHitC;
    logic DataExcM;
    exc_cause_t DataExcCauseM;
    logic [FINAL_DATA_WIDTH-1:0] DataTvalM;
    mis_state_t MisPart;
    logic FlushW;
    logic StallW;

    logic ValidW;
    logic signed [FINAL_DATA_WIDTH-1:0] ReadDataW;
    gpr_t RdW;
    logic RegWriteW;
    selector_t SelectorW;
    logic [FINAL_DATA_WIDTH-1:0] PCPlus4W;
    logic [FINAL_DATA_WIDTH-1:0] CsrOutW;
    logic signed [FINAL_DATA_WIDTH-1:0] ALUOutW;
    fpr_t RdFW;
    logic [FINAL_FLP_WIDTH-1:0] FPUOutW;
    move_operation_t MoveOperationW;
    logic FPURegWriteW;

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
        output FPUOutM;
        output FpStoreDataM;
        output MoveOperationM;
        output FPURegWriteM;
        output FpLoadM;
        output AmoM;
        output AmoOpM;
        output FenceReq, InjResp, InjLo, InjHi;
        output SatpMode,SatpAsid, SatpPpn, MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid, TLBFlushVPN, TLBFlushAsid;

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
        input FPUOutM;
        input FpStoreDataM;
        input MoveOperationM;
        input FPURegWriteM;
        input FpLoadM;
        input AmoM;
        input AmoOpM;
        input FenceReq, InjResp, InjLo, InjHi, AxiReq, Busy;
        input SatpMode,SatpAsid, SatpPpn, MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid, TLBFlushVPN, TLBFlushAsid, FenceIM;
        input ITLBMissF, VAddrI, FaultClearI;
        input PTWBusy, DTLBHit, DTLBVAFault, PtePmpFault, IoM, UncachedM, UcDone, HitLevel, HitClass, ITLBWaitF, RefillI, RefillVPN, RefillPPN, RefillLevel, RefillFlags, RefillAsid, FaultI, FaultAccI;

        input CacheHitM, CacheHitC;
        input DataExcM;
        input DataExcCauseM;
        input DataTvalM, MisPart;
        input ValidW;
        input ReadDataW;
        input RdW;
        input RegWriteW;
        input SelectorW;
        input PCPlus4W;
        input CsrOutW;
        input ALUOutW;
        input RdFW;
        input FPUOutW;
        input MoveOperationW;
        input FPURegWriteW;

    endclocking:pck

    // Drives the interface inputs to their reset values.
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
        FPUOutM <= 0;
        FpStoreDataM <= '0;
        MoveOperationM <= FPUToFPU;
        FPURegWriteM <= 0;
        FpLoadM <= 0;
        AmoM <= 0;
        AmoOpM <= AMO_ADD;
        FenceReq <= 0;
        InjResp <= AXI_OKAY;
        InjLo <= '0;
        InjHi <= '1;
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

    // Drives the driver item onto the interface signals.
    task drv2intf (mem_item drv);
        @(mck);
        rst <= drv.rst;
        if(!pck.StallW)
        begin
            mck.ValidM <= drv.ValidM;
            mck.DataMode <= drv.DataMode;
            if (drv.TLBFlush && drv.TLBFlushAnyVA && drv.TLBFlushAnyAsid)
            begin
                mck.PmpCfg <= drv.PmpCfg;
                mck.PmpAddr <= drv.PmpAddr;
                mck.SatpMode <= drv.SatpMode;
                mck.SatpPpn <= table_ppn((vm_levels(drv.SatpMode) > 0) ? vm_levels(drv.SatpMode) - 1 : 0);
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
            mck.FPUOutM <= drv.FPUOutM;
            mck.FpStoreDataM <= drv.FpStoreDataM;
            mck.MoveOperationM <= drv.MoveOperationM;
            mck.FPURegWriteM <= drv.FPURegWriteM;
            mck.FpLoadM <= drv.FpLoadM;
            mck.AmoM <= drv.AmoM;
            mck.AmoOpM <= drv.AmoOpM;
            mck.FenceReq <= drv.FenceReq;
            mck.InjResp <= drv.InjResp;
            mck.InjLo <= drv.InjLo;
            mck.InjHi <= drv.InjHi;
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
            mck.TLBFlush <= 0;
        end
    endtask:drv2intf


    // Samples the passive clocking block into the monitor item.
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
        mon.FPUOutM = pck.FPUOutM;
        mon.FpStoreDataM = pck.FpStoreDataM;
        mon.MoveOperationM = pck.MoveOperationM;
        mon.FPURegWriteM = pck.FPURegWriteM;
        mon.FpLoadM = pck.FpLoadM;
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
        mon.FenceReq = pck.FenceReq;
        mon.InjResp = pck.InjResp;
        mon.InjLo = pck.InjLo;
        mon.InjHi = pck.InjHi;
        mon.AxiReq = pck.AxiReq;
        mon.Busy = pck.Busy;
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
        mon.CacheHitC = pck.CacheHitC;
        mon.DataExcM = pck.DataExcM;
        mon.DataExcCauseM = pck.DataExcCauseM;
        mon.DataTvalM = pck.DataTvalM;
        mon.MisPart = pck.MisPart;
        mon.ValidW = pck.ValidW;
        mon.ReadDataW = pck.ReadDataW;
        mon.RdW = pck.RdW;
        mon.RegWriteW = pck.RegWriteW;
        mon.SelectorW = pck.SelectorW;
        mon.PCPlus4W = pck.PCPlus4W;
        mon.CsrOutW = pck.CsrOutW;
        mon.ALUOutW = pck.ALUOutW;
        mon.RdFW = pck.RdFW;
        mon.FPUOutW = pck.FPUOutW;
        mon.MoveOperationW = pck.MoveOperationW;
        mon.FPURegWriteW = pck.FPURegWriteW;
    endtask:intf2mon

    modport RISC (clocking pck);
endinterface: mem_interface
