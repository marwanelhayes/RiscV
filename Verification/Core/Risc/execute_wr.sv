import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import pipe_pkg::*;

// Used by risc_top via bind.
interface execute_wr
(
    input clk,
    input logic rst,
    input idex_t IdExE,
    input exmem_t ExMemM,
    input logic DataExcM,
    input exc_cause_t DataExcCauseM,
    input logic [FINAL_DATA_WIDTH-1:0] DataTvalM,
    input logic [2:0] ForwardAE,
    input logic [2:0] ForwardBE,
    input logic [63:0] MTime,
    input logic [1:0] ForwardFloatingAE,
    input logic [1:0] ForwardFloatingBE,
    input logic [1:0] ForwardFloatingCE,
    input logic signed [FINAL_DATA_WIDTH-1:0] ResultW,
    input logic [FINAL_FLP_WIDTH-1:0] FPUOutW,
    input logic TimerInterrupt,
    input logic ExternalInterrupt,
    input logic SoftwareInterrupt,
    input logic SExternalInterrupt,
    input logic StallE,
    input logic StallM,
    input logic FlushM,
    input logic PCSrcE,
    input logic [FINAL_DATA_WIDTH-1:0] PCTargetE,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutM,
    input logic TrapIsSet, TrapTakenM, TrapPendingM, SerializeM,
    input vm_mode_t SatpMode,
    input logic [MMU_ASID_W-1:0] SatpAsid, TLBFlushAsid,
    input logic [MMU_PPN_W-1:0] SatpPpn,
    input logic [MMU_VPN_W-1:0] TLBFlushVPN,
    input logic MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutPC,
    input logic FsOff,
    input logic [2:0] Frm,
    input logic FPUBusyE,
    input logic FPUDoneE,
    input logic WfiStallE
);

    execute_interface execute_intf
    (
        .clk(clk)
    );

    // Copies the execute-stage DUT signals into the interface.
    always_comb
    begin
        execute_intf.rst = rst;
        execute_intf.ValidE = IdExE.ValidE;
        execute_intf.RD1E = IdExE.RD1E;
        execute_intf.RD2E = IdExE.RD2E;
        execute_intf.SignImmE = IdExE.SignImmE;
        execute_intf.PCPlus4E = IdExE.PCPlus4E;
        execute_intf.PCBranchE = IdExE.PCBranchE;
        execute_intf.ALUControlE = IdExE.ALUControlE;
        execute_intf.funct3E = IdExE.funct3E;
        execute_intf.BranchE = IdExE.BranchE;
        execute_intf.JumpE = IdExE.JumpE;
        execute_intf.JalrE = IdExE.JalrE;
        execute_intf.AuipcE = IdExE.AuipcE;
        execute_intf.WordOpE = IdExE.WordOpE;
        execute_intf.ForwardAE = ForwardAE;
        execute_intf.ForwardBE = ForwardBE;
        execute_intf.Rs1E = IdExE.Rs1E;
        execute_intf.RdE = IdExE.RdE;
        execute_intf.RegWriteE = IdExE.RegWriteE;
        execute_intf.CsrAccessE = IdExE.CsrAccessE;
        execute_intf.CsrOperationE = IdExE.CsrOperationE;
        execute_intf.CsrIndexE = IdExE.CsrIndexE;
        execute_intf.SelectorE = IdExE.SelectorE;
        execute_intf.ALUSrcE = IdExE.ALUSrcE;
        execute_intf.MemWriteE = IdExE.MemWriteE;
        execute_intf.MemReadE = IdExE.MemReadE;
        execute_intf.MRetE = IdExE.MRetE;
        execute_intf.SRetE = IdExE.SRetE;
        execute_intf.WfiE = IdExE.WfiE;
        execute_intf.SFenceVmaE = IdExE.SFenceVmaE;
        execute_intf.AmoE = IdExE.AmoE;
        execute_intf.AmoOpE = IdExE.AmoOpE;
        execute_intf.MTime = MTime;
        execute_intf.EcallE = IdExE.EcallE;
        execute_intf.EbreakE = IdExE.EbreakE;
        execute_intf.IllegaleInstructionE = IdExE.IllegaleInstructionE;
        execute_intf.FetchExcE = IdExE.FetchExcE;
        execute_intf.FetchExcCauseE = IdExE.FetchExcCauseE;
        execute_intf.FetchExcHiE = IdExE.FetchExcHiE;
        execute_intf.IsCompressedE = IdExE.IsCompressedE;
        execute_intf.DataExcM = DataExcM;
        execute_intf.DataExcCauseM = DataExcCauseM;
        execute_intf.DataTvalM = DataTvalM;
        execute_intf.RdFE = IdExE.RdFE;
        execute_intf.RD1FE = IdExE.RD1FE;
        execute_intf.RD2FE = IdExE.RD2FE;
        execute_intf.FPUControlE = IdExE.FPUControlE;
        execute_intf.FmtE = IdExE.FmtE;
        execute_intf.RoundModeE = IdExE.RoundModeE;
        execute_intf.FPURegWriteE = IdExE.FPURegWriteE;
        execute_intf.FPUValidE = IdExE.FPUValidE;
        execute_intf.MoveOperationE = IdExE.MoveOperationE;
        execute_intf.ForwardFloatingAE = ForwardFloatingAE;
        execute_intf.ForwardFloatingBE = ForwardFloatingBE;
        execute_intf.ForwardFloatingCE = ForwardFloatingCE;
        execute_intf.RD3FE = IdExE.RD3FE;
        execute_intf.FpLoadE = IdExE.FpLoadE;
        execute_intf.FpStoreE = IdExE.FpStoreE;
        execute_intf.Rs1FE = IdExE.Rs1FE;
        execute_intf.Rs2FE = IdExE.Rs2FE;
        execute_intf.ResultW = ResultW;
        execute_intf.FPUOutW = FPUOutW;
        execute_intf.TimerInterrupt = TimerInterrupt;
        execute_intf.ExternalInterrupt = ExternalInterrupt;
        execute_intf.SoftwareInterrupt = SoftwareInterrupt;
        execute_intf.SExternalInterrupt = SExternalInterrupt;
        execute_intf.StallE = StallE;
        execute_intf.StallM = StallM;
        execute_intf.FlushM = FlushM;
        execute_intf.ValidM = ExMemM.ValidM;
        execute_intf.ALUOutM = ExMemM.ALUOutM;
        execute_intf.WriteDataM = ExMemM.WriteDataM;
        execute_intf.RdM = ExMemM.RdM;
        execute_intf.PCSrcE = PCSrcE;
        execute_intf.PCTargetE = PCTargetE;
        execute_intf.RegWriteM = ExMemM.RegWriteM;
        execute_intf.PCPlus4M = ExMemM.PCPlus4M;
        execute_intf.IsCompressedM = ExMemM.IsCompressedM;
        execute_intf.SelectorM = ExMemM.SelectorM;
        execute_intf.funct3M = ExMemM.funct3M;
        execute_intf.CsrOutM = CsrOutM;
        execute_intf.MemWriteM = ExMemM.MemWriteM;
        execute_intf.MemReadM = ExMemM.MemReadM;
        execute_intf.AmoM = ExMemM.AmoM;
        execute_intf.AmoOpM = ExMemM.AmoOpM;
        execute_intf.TrapIsSet = TrapIsSet;
        execute_intf.TrapTakenM = TrapTakenM;
        execute_intf.TrapPendingM = TrapPendingM;
        execute_intf.SerializeM = SerializeM;
        execute_intf.SatpMode = SatpMode;
        execute_intf.SatpAsid = SatpAsid;
        execute_intf.SatpPpn = SatpPpn;
        execute_intf.MStatusSUM = MStatusSUM;
        execute_intf.MStatusMXR = MStatusMXR;
        execute_intf.TLBFlush = TLBFlush;
        execute_intf.TLBFlushAnyVA = TLBFlushAnyVA;
        execute_intf.TLBFlushAnyAsid = TLBFlushAnyAsid;
        execute_intf.TLBFlushVPN = TLBFlushVPN;
        execute_intf.TLBFlushAsid = TLBFlushAsid;
        execute_intf.CsrOutPC = CsrOutPC;
        execute_intf.RdFM = ExMemM.RdFM;
        execute_intf.FpFlagsM = ExMemM.FpFlagsM;
        execute_intf.FpLoadM = ExMemM.FpLoadM;
        execute_intf.FsOff = FsOff;
        execute_intf.Frm = Frm;
        execute_intf.FPUOutM = ExMemM.FPUOutM;
        execute_intf.FpStoreDataM = ExMemM.FpStoreDataM;
        execute_intf.FPURegWriteM = ExMemM.FPURegWriteM;
        execute_intf.MoveOperationM = ExMemM.MoveOperationM;
        execute_intf.FPUBusyE = FPUBusyE;
        execute_intf.FPUDoneE = FPUDoneE;
        execute_intf.WfiStallE = WfiStallE;
        execute_intf.MemStallBit = 1'b0;
    end

    // Publishes the execute virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual execute_interface)::set(null,"","INTF",execute_intf.RISC);
    end
endinterface
