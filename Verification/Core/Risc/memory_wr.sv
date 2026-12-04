// =============================================================================
// memory_wr.sv
// -----------------------------------------------------------------------------
// Bind wrapper for the Memory stage inside the full core (risc_top).
//
// Bound into the Memory stage instance; copies its ports onto a mem_interface
// and publishes it in uvm_config_db, so the Memory stage environment
// monitors the stage passively inside riscv_processor.
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;

interface memory_wr 
(
    input                                         clk,
    input                                         rst,
    input priv_mode_t                             DataMode,
    input logic            [7:0]                  PmpCfg          [PMP_ENTRIES],
    input logic            [PMP_ADDR_W-1:0]       PmpAddr         [PMP_ENTRIES],
    input                                         ValidM,
    input                                         TrapPendingM,
    input                                         FlushW,
    input                                         MemReadM,
    input                                         StallW,
    input logic                                   CacheHitM,
    input logic                                   DataExcM,
    input exc_cause_t                             DataExcCauseM,
    input signed           [FINAL_DATA_WIDTH-1:0] ALUOutM,
    input signed           [FINAL_DATA_WIDTH-1:0] WriteDataM,
    input                  [FINAL_DATA_WIDTH-1:0] PCPlus4M,
    input gpr_t                                   RdM,
    input logic            [2:0]                  funct3M,
    input                                         RegWriteM,
    input logic            [FINAL_DATA_WIDTH-1:0] CsrOutM,
    input selector_t                              SelectorM,
    input                                         MemWriteM,
    input fpr_t                                   RdFM,
    input logic                                   OverflowM,
    input logic                                   UnderflowM,
    input logic                                   NaNM,
    input logic                                   InfM,
    input logic                                   ZeroM,
    input logic                                   InvalidDivM,
    input logic            [FINAL_FLP_WIDTH-1:0]  FPUOutM,
    input move_operation_t                        MoveOperationM,
    input                                         FPURegWriteM,
    input                                         AmoM,
    input amo_op_t                                AmoOpM,
    input vm_mode_t                               SatpMode,
    input logic            [MMU_ASID_W-1:0]       SatpAsid,
    input logic            [MMU_PPN_W-1:0]        SatpPpn,
    input logic                                   MStatusSUM,
    input logic                                   MStatusMXR,
    input logic                                   TLBFlush,
    input logic                                   TLBFlushAnyVA,
    input logic                                   TLBFlushAnyAsid,
    input logic            [MMU_VPN_W-1:0]        TLBFlushVPN,
    input logic            [MMU_ASID_W-1:0]       TLBFlushAsid,
    input logic                                   FenceIM,
    input logic                                   ITLBMissF,
    input logic            [FINAL_DATA_WIDTH-1:0] VAddrI,
    input logic                                   FaultClearI,
    input logic                                   PTWBusy,
    input logic                                   ITLBWaitF,
    input logic                                   RefillI,
    input logic            [MMU_VPN_W-1:0]        RefillVPN,
    input logic            [MMU_PPN_W-1:0]        RefillPPN,
    input logic            [2:0]                  RefillLevel,
    input logic            [6:0]                  RefillFlags,
    input logic            [MMU_ASID_W-1:0]       RefillAsid,
    input logic                                   DTLBHit,
    input logic                                   DTLBVAFault,
    input logic                                   FaultI,
    input logic                                   FaultAccI,
    
    input logic                                   ValidW,
    input logic signed     [FINAL_DATA_WIDTH-1:0] ReadDataW,
    input gpr_t                                   RdW,
    input logic                                   RegWriteW,
    input selector_t                              SelectorW,
    input logic            [FINAL_DATA_WIDTH-1:0] PCPlus4W,
    input logic            [FINAL_DATA_WIDTH-1:0] CsrOutW,
    input logic signed     [FINAL_DATA_WIDTH-1:0] ALUOutW,
    input fpr_t                                   RdFW,
    input logic                                   OverflowW,
    input logic                                   UnderflowW,
    input logic                                   NaNW,
    input logic                                   InfW,
    input logic                                   ZeroW,
    input logic                                   InvalidDivW,
    input logic            [FINAL_FLP_WIDTH-1:0]  FPUOutW,
    input move_operation_t                        MoveOperationW,
    input logic                                   FPURegWriteW
);
    mem_interface mem_intf 
    (
        .clk(clk)
    );
    always_comb
    begin
        mem_intf.rst = rst;
        mem_intf.DataMode = DataMode;
        mem_intf.PmpCfg = PmpCfg;
        mem_intf.PmpAddr = PmpAddr;
        mem_intf.ValidM = ValidM;
        mem_intf.TrapPendingM = TrapPendingM;
        mem_intf.FlushW = FlushW;
        mem_intf.MemReadM = MemReadM;
        mem_intf.StallW = StallW;
        mem_intf.CacheHitM = CacheHitM;
        mem_intf.DataExcM = DataExcM;
        mem_intf.DataExcCauseM = DataExcCauseM;
        mem_intf.ALUOutM = ALUOutM;
        mem_intf.WriteDataM = WriteDataM;
        mem_intf.PCPlus4M = PCPlus4M;
        mem_intf.RdM = RdM;
        mem_intf.funct3M = funct3M;
        mem_intf.RegWriteM = RegWriteM;
        mem_intf.CsrOutM = CsrOutM;
        mem_intf.SelectorM = SelectorM;
        mem_intf.MemWriteM = MemWriteM;
        mem_intf.RdFM = RdFM;
        mem_intf.OverflowM = OverflowM;
        mem_intf.UnderflowM = UnderflowM;
        mem_intf.NaNM = NaNM;
        mem_intf.InfM = InfM;
        mem_intf.ZeroM = ZeroM;
        mem_intf.InvalidDivM = InvalidDivM;
        mem_intf.FPUOutM = FPUOutM;
        mem_intf.MoveOperationM = MoveOperationM;
        mem_intf.FPURegWriteM = FPURegWriteM;
        mem_intf.AmoM = AmoM;
        mem_intf.AmoOpM = AmoOpM;
        mem_intf.SatpMode = SatpMode;
        mem_intf.SatpAsid = SatpAsid;
        mem_intf.SatpPpn = SatpPpn;
        mem_intf.MStatusSUM = MStatusSUM;
        mem_intf.MStatusMXR = MStatusMXR;
        mem_intf.TLBFlush = TLBFlush;
        mem_intf.TLBFlushAnyVA = TLBFlushAnyVA;
        mem_intf.TLBFlushAnyAsid = TLBFlushAnyAsid;
        mem_intf.TLBFlushVPN = TLBFlushVPN;
        mem_intf.TLBFlushAsid = TLBFlushAsid;
        mem_intf.FenceIM = FenceIM;
        mem_intf.ITLBMissF = ITLBMissF;
        mem_intf.VAddrI = VAddrI;
        mem_intf.FaultClearI = FaultClearI;
        mem_intf.PTWBusy = PTWBusy;
        mem_intf.ITLBWaitF = ITLBWaitF;
        mem_intf.RefillI = RefillI;
        mem_intf.RefillVPN = RefillVPN;
        mem_intf.RefillPPN = RefillPPN;
        mem_intf.RefillLevel = RefillLevel;
        mem_intf.RefillAsid = RefillAsid;
        mem_intf.DTLBHit = DTLBHit;
        mem_intf.DTLBVAFault = DTLBVAFault;
        mem_intf.PtePmpFault = 1'b0;     // DTLB entry / PMP views are only tied in mem_top
        mem_intf.HitLevel = '0;
        mem_intf.HitClass = '0;
        mem_intf.RefillFlags = RefillFlags;
        mem_intf.FaultI = FaultI;
        mem_intf.FaultAccI = FaultAccI;

        mem_intf.ValidW = ValidW;
        mem_intf.ReadDataW = ReadDataW;
        mem_intf.RdW = RdW;
        mem_intf.RegWriteW = RegWriteW;
        mem_intf.SelectorW = SelectorW;
        mem_intf.PCPlus4W = PCPlus4W;
        mem_intf.CsrOutW = CsrOutW;
        mem_intf.ALUOutW = ALUOutW;
        mem_intf.RdFW = RdFW;
        mem_intf.OverflowW = OverflowW;
        mem_intf.UnderflowW = UnderflowW;
        mem_intf.NaNW = NaNW;
        mem_intf.InfW = InfW;
        mem_intf.ZeroW = ZeroW;
        mem_intf.InvalidDivW = InvalidDivW;
        mem_intf.FPUOutW = FPUOutW;
        mem_intf.MoveOperationW = MoveOperationW;
        mem_intf.FPURegWriteW = FPURegWriteW;
    end

    initial
    begin
        uvm_config_db #(virtual mem_interface)::set(null,"","INTF",mem_intf.RISC);
    end


endinterface