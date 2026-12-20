import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import pipe_pkg::*;

// Used by risc_top via bind.
interface decode_wr
(
    input clk,
    input rst,
    input ifid_t IfIdD,
    input gpr_t RdW,
    input RegWriteW,
    input signed [FINAL_DATA_WIDTH-1:0] ResultW,
    input fpr_t RdFW,
    input [FINAL_FLP_WIDTH-1:0] FPUOutW,
    input FPURegWriteW,
    input [2:0] Frm,
    input FsOff,
    input FlushE,
    input StallE,
    input gpr_t Rs1D,
    input gpr_t Rs2D,
    input idex_t IdExE,
    input fpr_t Rs1FD,
    input fpr_t Rs2FD,
    input fpr_t Rs3FD,
    input logic FpReadsD
);

    decode_interface decode_intf
    (
        .clk(clk)
    );

    // Copies the decode-stage DUT signals into the interface.
    always_comb
    begin
        decode_intf.rst = rst;
        decode_intf.PCPlus4D = IfIdD.PCPlus4D;
        decode_intf.InstructionD = IfIdD.InstructionD;
        decode_intf.ValidD = IfIdD.ValidD;
        decode_intf.FetchExcD = IfIdD.FetchExcD;
        decode_intf.FetchExcCauseD = IfIdD.FetchExcCauseD;
        decode_intf.IsCompressedD = IfIdD.IsCompressedD;
        decode_intf.FetchExcHiD = IfIdD.FetchExcHiD;
        decode_intf.RdW = RdW;
        decode_intf.RegWriteW = RegWriteW;
        decode_intf.ResultW = ResultW;
        decode_intf.RdFW = RdFW;
        decode_intf.FPUOutW = FPUOutW;
        decode_intf.FPURegWriteW = FPURegWriteW;
        decode_intf.Frm = Frm;
        decode_intf.FsOff = FsOff;
        decode_intf.FlushE = FlushE;
        decode_intf.StallE = StallE;
        decode_intf.Rs1E = IdExE.Rs1E;
        decode_intf.Rs2E = IdExE.Rs2E;
        decode_intf.Rs1D = Rs1D;
        decode_intf.Rs2D = Rs2D;
        decode_intf.RdE = IdExE.RdE;
        decode_intf.RD1E = IdExE.RD1E;
        decode_intf.RD2E = IdExE.RD2E;
        decode_intf.ValidE = IdExE.ValidE;
        decode_intf.FetchExcE = IdExE.FetchExcE;
        decode_intf.FetchExcCauseE = IdExE.FetchExcCauseE;
        decode_intf.IsCompressedE = IdExE.IsCompressedE;
        decode_intf.FetchExcHiE = IdExE.FetchExcHiE;
        decode_intf.JumpE = IdExE.JumpE;
        decode_intf.JalrE = IdExE.JalrE;
        decode_intf.ALUControlE = IdExE.ALUControlE;
        decode_intf.SignImmE = IdExE.SignImmE;
        decode_intf.PCBranchE = IdExE.PCBranchE;
        decode_intf.RegWriteE = IdExE.RegWriteE;
        decode_intf.SelectorE = IdExE.SelectorE;
        decode_intf.MemWriteE = IdExE.MemWriteE;
        decode_intf.MemReadE = IdExE.MemReadE;
        decode_intf.BranchE = IdExE.BranchE;
        decode_intf.ALUSrcE = IdExE.ALUSrcE;
        decode_intf.AuipcE = IdExE.AuipcE;
        decode_intf.WordOpE = IdExE.WordOpE;
        decode_intf.AmoE = IdExE.AmoE;
        decode_intf.AmoOpE = IdExE.AmoOpE;
        decode_intf.CsrOperationE = IdExE.CsrOperationE;
        decode_intf.CsrIndexE = IdExE.CsrIndexE;
        decode_intf.CsrAccessE = IdExE.CsrAccessE;
        decode_intf.EcallE = IdExE.EcallE;
        decode_intf.EbreakE = IdExE.EbreakE;
        decode_intf.MRetE = IdExE.MRetE;
        decode_intf.SRetE = IdExE.SRetE;
        decode_intf.WfiE = IdExE.WfiE;
        decode_intf.SFenceVmaE = IdExE.SFenceVmaE;
        decode_intf.IllegaleInstructionE = IdExE.IllegaleInstructionE;
        decode_intf.funct3E = IdExE.funct3E;
        decode_intf.PCPlus4E = IdExE.PCPlus4E;
        decode_intf.RdFE = IdExE.RdFE;
        decode_intf.RD1FE = IdExE.RD1FE;
        decode_intf.RD2FE = IdExE.RD2FE;
        decode_intf.FPUControlE = IdExE.FPUControlE;
        decode_intf.FmtE = IdExE.FmtE;
        decode_intf.RoundModeE = IdExE.RoundModeE;
        decode_intf.FPURegWriteE = IdExE.FPURegWriteE;
        decode_intf.MoveOperationE = IdExE.MoveOperationE;
        decode_intf.Rs1FE = IdExE.Rs1FE;
        decode_intf.Rs2FE = IdExE.Rs2FE;
        decode_intf.FPUValidE = IdExE.FPUValidE;
        decode_intf.Rs1FD = Rs1FD;
        decode_intf.Rs2FD = Rs2FD;
        decode_intf.Rs3FD = Rs3FD;
        decode_intf.Rs3FE = IdExE.Rs3FE;
        decode_intf.RD3FE = IdExE.RD3FE;
        decode_intf.FpReadsD = FpReadsD;
        decode_intf.FpLoadE = IdExE.FpLoadE;
        decode_intf.FpStoreE = IdExE.FpStoreE;
    end

    // Publishes the decode virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual decode_interface)::set(null,"","INTF",decode_intf);
    end

endinterface
