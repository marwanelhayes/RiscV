// =============================================================================
// decode_sva.sv
// -----------------------------------------------------------------------------
// ID/EX timing and register-file write-through assertions, bound by module
// type (decode_top, risc_top):
//   bind decode_stage decode_sva DecodeSva (.*);
// A extension: AmoE / AmoOpE travel through ID/EX like the other controls,
// and a legal AMO opcode decodes as LR (read), SC (write) or AMO* (both).
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module decode_sva (
    input logic clk, rst,
    input logic StallE, FlushE,
    input logic ValidD, ValidE,
    input gpr_t RdD, RdE, Rs1D, Rs2D, RdW,
    input logic RegWriteD, RegWriteE, MemWriteE, FPURegWriteE, FPUValidD, FPUValidE, RegWriteW,
    input logic [FINAL_DATA_WIDTH-1:0] PCPlus4D, PCPlus4E, RD1D, RD2D, ResultW,

    // ── A extension ─────────────────────────────────────────────────────────────
    input opcode_t opcodeD,
    input logic [2:0] funct3D,
    input logic FenceIE, WfiE,
    input logic IllegaleInstructionD, MemReadD, MemWriteD, AmoD, AmoE,
    input amo_op_t AmoOpD, AmoOpE,

    // ── F extension ─────────────────────────────────────────────────────────────
    input logic FpLoadD, FpStoreD, FpInsnD, FpReadsD, FPURegWriteD, FsOff, IllegaleInstructionE
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    a_flush: assert property (FlushE |=> !ValidE && !RegWriteE && !MemWriteE && !FPURegWriteE && !FPUValidE && !AmoE && !FenceIE && !WfiE && RdE == zero)
        else uvm_report_error("SVA_DECODE", "FlushE did not leave a bubble in ID/EX");
    a_flush_cover: cover property (FlushE |=> !ValidE && !RegWriteE && !MemWriteE && !FPURegWriteE && !FPUValidE && !AmoE && !FenceIE && !WfiE && RdE == zero);
    a_stall: assert property (StallE && !FlushE |=> $stable({ValidE, RdE, RegWriteE, FPUValidE, PCPlus4E, AmoE, AmoOpE, FenceIE, WfiE}))
        else uvm_report_error("SVA_DECODE", "ID/EX changed while StallE");
    a_stall_cover: cover property (StallE && !FlushE |=> $stable({ValidE, RdE, RegWriteE, FPUValidE, PCPlus4E, AmoE, AmoOpE, FenceIE, WfiE}));
    a_advance: assert property (!StallE && !FlushE |=> ValidE == $past(ValidD) && RdE == $past(RdD) &&
                                RegWriteE == $past(RegWriteD) && FPUValidE == $past(FPUValidD) && PCPlus4E == $past(PCPlus4D) &&
                                AmoE == $past(AmoD) && AmoOpE == $past(AmoOpD))
        else uvm_report_error("SVA_DECODE", "ID/EX did not capture the decoded instruction");
    a_advance_cover: cover property (!StallE && !FlushE |=> ValidE == $past(ValidD) && RdE == $past(RdD) &&
                                RegWriteE == $past(RegWriteD) && FPUValidE == $past(FPUValidD) && PCPlus4E == $past(PCPlus4D) &&
                                AmoE == $past(AmoD) && AmoOpE == $past(AmoOpD));
    a_fence_i_decode: assert property (!StallE && !FlushE && ValidD |=>
        FenceIE == $past(opcodeD == MISC_MEM && funct3D == 3'b001))
        else uvm_report_error("SVA_DECODE", "incorrect FENCE.I decode");
    c_fence_i_reserved: cover property (ValidE && FenceIE && RdE != zero);
    // GPR file writes on negedge, so a WB write is visible to decode the same cycle
    a_wt_rs1: assert property (RegWriteW && RdW != zero && Rs1D == RdW |-> RD1D == ResultW)
        else uvm_report_error("SVA_DECODE", "rs1 read missed same-cycle WB write");
    a_wt_rs1_cover: cover property (RegWriteW && RdW != zero && Rs1D == RdW |-> RD1D == ResultW);
    a_wt_rs2: assert property (RegWriteW && RdW != zero && Rs2D == RdW |-> RD2D == ResultW)
        else uvm_report_error("SVA_DECODE", "rs2 read missed same-cycle WB write");
    a_wt_rs2_cover: cover property (RegWriteW && RdW != zero && Rs2D == RdW |-> RD2D == ResultW);
    a_known: assert property (!$isunknown({ValidE, RegWriteE, MemWriteE, FPUValidE, AmoE}))
        else uvm_report_error("SVA_DECODE", "X on ID/EX control");
    a_known_cover: cover property (!$isunknown({ValidE, RegWriteE, MemWriteE, FPUValidE, AmoE}));

    // ── A extension ─────────────────────────────────────────────────────────────
    a_amo_decode: assert property (opcodeD == AMO && !IllegaleInstructionD |->
                                   AmoD && RegWriteD && MemReadD == (AmoOpD != AMO_SC) && MemWriteD == (AmoOpD != AMO_LR))
        else uvm_report_error("SVA_DECODE", "AMO opcode decoded with wrong LR/SC/AMO* controls");
    a_amo_decode_cover: cover property (opcodeD == AMO && !IllegaleInstructionD |->
                                   AmoD && RegWriteD && MemReadD == (AmoOpD != AMO_SC) && MemWriteD == (AmoOpD != AMO_LR));
    a_amo_only_opcode: assert property (AmoD |-> opcodeD == AMO)
        else uvm_report_error("SVA_DECODE", "AmoD raised for a non-AMO opcode");
    a_amo_only_opcode_cover: cover property (AmoD |-> opcodeD == AMO);
    c_amo_lr: cover property (ValidD && AmoD && !IllegaleInstructionD && AmoOpD == AMO_LR);
    c_amo_sc: cover property (ValidD && AmoD && !IllegaleInstructionD && AmoOpD == AMO_SC);
    c_amo_rmw: cover property (ValidD && AmoD && !IllegaleInstructionD && !(AmoOpD inside {AMO_LR, AMO_SC}));
    c_amo_illegal: cover property (ValidD && opcodeD == AMO && IllegaleInstructionD);

    // ── F extension: FLW / FSW controls, FS Off (Unpriv §20.5, Priv §3.1.6.7) ───────
    a_flw_decode: assert property (FpLoadD |-> MemReadD && FPURegWriteD && !MemWriteD && !FpReadsD)
        else uvm_report_error("SVA_DECODE", "FLW decoded with wrong load / FPR-write controls");
    a_flw_decode_cover: cover property (FpLoadD && MemReadD && FPURegWriteD && !MemWriteD && !FpReadsD);
    a_fsw_decode: assert property (FpStoreD |-> MemWriteD && !MemReadD && !FPURegWriteD && FpReadsD)
        else uvm_report_error("SVA_DECODE", "FSW decoded with wrong store / FPR-read controls");
    a_fsw_decode_cover: cover property (FpStoreD && MemWriteD && !MemReadD && !FPURegWriteD && FpReadsD);
    a_fs_off: assert property (!StallE && !FlushE && FpInsnD && FsOff |=> IllegaleInstructionE)
        else uvm_report_error("SVA_DECODE", "F opcode with FS Off was not flagged illegal");
    a_fs_off_cover: cover property (!StallE && !FlushE && FpInsnD && FsOff |=> IllegaleInstructionE);
    c_fs_off_flw: cover property (ValidD && FsOff && FpLoadD);
    c_fs_off_fsw: cover property (ValidD && FsOff && FpStoreD);
endmodule
