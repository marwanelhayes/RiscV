import uvm_pkg::*;
import shared_pkg::*;
import pipe_pkg::*;

// Used by decode_stage via bind as DecodeSva.
module decode_sva (
    input logic clk, rst,
    input logic StallE, FlushE,
    input ifid_t IfIdD,
    input idex_t IdExE,
    input gpr_t RdD, Rs1D, Rs2D, RdW,
    input logic RegWriteD, FPUValidD, RegWriteW,
    input logic [FINAL_DATA_WIDTH-1:0] RD1D, RD2D, ResultW,

    input opcode_t opcodeD,
    input logic [2:0] funct3D,
    input logic IllegaleInstructionD, MemReadD, MemWriteD, AmoD,
    input amo_op_t AmoOpD,

    input logic FpLoadD, FpStoreD, FpInsnD, FpReadsD, FPURegWriteD, FsOff
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that a flush of ID/EX produces a bubble with its control bits and RdE cleared.
    a_flush: assert property (FlushE |=> !IdExE.ValidE && !IdExE.RegWriteE && !IdExE.MemWriteE && !IdExE.FPURegWriteE && !IdExE.FPUValidE && !IdExE.AmoE && !IdExE.FenceIE && !IdExE.WfiE && IdExE.RdE == zero)
        else uvm_report_error("SVA_DECODE", "FlushE did not leave a bubble in ID/EX");
    // Covers a flush of ID/EX producing a bubble.
    a_flush_cover: cover property (FlushE |=> !IdExE.ValidE && !IdExE.RegWriteE && !IdExE.MemWriteE && !IdExE.FPURegWriteE && !IdExE.FPUValidE && !IdExE.AmoE && !IdExE.FenceIE && !IdExE.WfiE && IdExE.RdE == zero);
    // Checks that ID/EX holds its values while StallE is asserted without a flush.
    a_stall: assert property (StallE && !FlushE |=> $stable({IdExE.ValidE, IdExE.RdE, IdExE.RegWriteE, IdExE.FPUValidE, IdExE.PCPlus4E, IdExE.AmoE, IdExE.AmoOpE, IdExE.FenceIE, IdExE.WfiE}))
        else uvm_report_error("SVA_DECODE", "ID/EX changed while StallE");
    // Covers a stall of ID/EX holding its values.
    a_stall_cover: cover property (StallE && !FlushE |=> $stable({IdExE.ValidE, IdExE.RdE, IdExE.RegWriteE, IdExE.FPUValidE, IdExE.PCPlus4E, IdExE.AmoE, IdExE.AmoOpE, IdExE.FenceIE, IdExE.WfiE}));
    // Checks that ID/EX captures the decoded values when neither stall nor flush is active.
    a_advance: assert property (!StallE && !FlushE |=> IdExE.ValidE == $past(IfIdD.ValidD) && IdExE.RdE == $past(RdD) &&
                                IdExE.RegWriteE == $past(RegWriteD) && IdExE.FPUValidE == $past(FPUValidD) && IdExE.PCPlus4E == $past(IfIdD.PCPlus4D) &&
                                IdExE.AmoE == $past(AmoD) && IdExE.AmoOpE == $past(AmoOpD))
        else uvm_report_error("SVA_DECODE", "ID/EX did not capture the decoded instruction");
    // Covers ID/EX capturing the decoded values.
    a_advance_cover: cover property (!StallE && !FlushE |=> IdExE.ValidE == $past(IfIdD.ValidD) && IdExE.RdE == $past(RdD) &&
                                IdExE.RegWriteE == $past(RegWriteD) && IdExE.FPUValidE == $past(FPUValidD) && IdExE.PCPlus4E == $past(IfIdD.PCPlus4D) &&
                                IdExE.AmoE == $past(AmoD) && IdExE.AmoOpE == $past(AmoOpD));
    // Checks that FENCE.I decode sets FenceIE only for MISC-MEM with funct3 001.
    a_fence_i_decode: assert property (!StallE && !FlushE && IfIdD.ValidD |=>
        IdExE.FenceIE == $past(opcodeD == MISC_MEM && funct3D == 3'b001))
        else uvm_report_error("SVA_DECODE", "incorrect FENCE.I decode");
    // Covers a FENCE.I that moves from decode to execute.
    a_fence_i_decode_cover: cover property (!StallE && !FlushE && IfIdD.ValidD && opcodeD == MISC_MEM && funct3D == 3'b001 ##1 IdExE.FenceIE);
    // Covers a valid FENCE.I reaching EX with a nonzero destination.
    c_fence_i_reserved: cover property (IdExE.ValidE && IdExE.FenceIE && IdExE.RdE != zero);
    // GPR file writes on negedge, so a WB write is visible to decode the same cycle
    a_wt_rs1: assert property (RegWriteW && RdW != zero && Rs1D == RdW |-> RD1D == ResultW)
        else uvm_report_error("SVA_DECODE", "rs1 read missed same-cycle WB write");
    // Covers a same-cycle WB write forwarded to the rs1 decode read.
    a_wt_rs1_cover: cover property (RegWriteW && RdW != zero && Rs1D == RdW |-> RD1D == ResultW);
    // Checks that a same-cycle WB write is forwarded to the rs2 decode read.
    a_wt_rs2: assert property (RegWriteW && RdW != zero && Rs2D == RdW |-> RD2D == ResultW)
        else uvm_report_error("SVA_DECODE", "rs2 read missed same-cycle WB write");
    // Covers a same-cycle WB write forwarded to the rs2 decode read.
    a_wt_rs2_cover: cover property (RegWriteW && RdW != zero && Rs2D == RdW |-> RD2D == ResultW);
    // Checks that the ID/EX control signals contain no X values.
    a_known: assert property (!$isunknown({IdExE.ValidE, IdExE.RegWriteE, IdExE.MemWriteE, IdExE.FPUValidE, IdExE.AmoE}))
        else uvm_report_error("SVA_DECODE", "X on ID/EX control");
    // Covers the ID/EX control signals being known.
    a_known_cover: cover property (!$isunknown({IdExE.ValidE, IdExE.RegWriteE, IdExE.MemWriteE, IdExE.FPUValidE, IdExE.AmoE}));

    // Checks that AMO opcodes decode with the expected LR, SC and AMO memory controls.
    a_amo_decode: assert property (opcodeD == AMO && !IllegaleInstructionD |->
                                   AmoD && RegWriteD && MemReadD == (AmoOpD != AMO_SC) && MemWriteD == (AmoOpD != AMO_LR))
        else uvm_report_error("SVA_DECODE", "AMO opcode decoded with wrong LR/SC/AMO* controls");
    // Covers AMO decode with the expected LR, SC and AMO memory controls.
    a_amo_decode_cover: cover property (opcodeD == AMO && !IllegaleInstructionD |->
                                   AmoD && RegWriteD && MemReadD == (AmoOpD != AMO_SC) && MemWriteD == (AmoOpD != AMO_LR));
    // Checks that AmoD is raised only for the AMO opcode.
    a_amo_only_opcode: assert property (AmoD |-> opcodeD == AMO)
        else uvm_report_error("SVA_DECODE", "AmoD raised for a non-AMO opcode");
    // Covers AmoD being raised only for the AMO opcode.
    a_amo_only_opcode_cover: cover property (AmoD |-> opcodeD == AMO);
    // Covers an LR decode.
    c_amo_lr: cover property (IfIdD.ValidD && AmoD && !IllegaleInstructionD && AmoOpD == AMO_LR);
    // Covers an SC decode.
    c_amo_sc: cover property (IfIdD.ValidD && AmoD && !IllegaleInstructionD && AmoOpD == AMO_SC);
    // Covers a read-modify-write AMO decode.
    c_amo_rmw: cover property (IfIdD.ValidD && AmoD && !IllegaleInstructionD && !(AmoOpD inside {AMO_LR, AMO_SC}));
    // Covers an illegal AMO-opcode decode.
    c_amo_illegal: cover property (IfIdD.ValidD && opcodeD == AMO && IllegaleInstructionD);

    // Checks that FLW decodes with load and FPR-write controls.
    a_flw_decode: assert property (FpLoadD |-> MemReadD && FPURegWriteD && !MemWriteD && !FpReadsD)
        else uvm_report_error("SVA_DECODE", "FLW decoded with wrong load / FPR-write controls");
    // Covers a valid FLW decode with load and FPR-write controls.
    a_flw_decode_cover: cover property (FpLoadD && MemReadD && FPURegWriteD && !MemWriteD && !FpReadsD);
    // Checks that FSW decodes with store and FPR-read controls.
    a_fsw_decode: assert property (FpStoreD |-> MemWriteD && !MemReadD && !FPURegWriteD && FpReadsD)
        else uvm_report_error("SVA_DECODE", "FSW decoded with wrong store / FPR-read controls");
    // Covers a valid FSW decode with store and FPR-read controls.
    a_fsw_decode_cover: cover property (FpStoreD && MemWriteD && !MemReadD && !FPURegWriteD && FpReadsD);
    // Checks that an F-extension instruction with FS Off is flagged illegal.
    a_fs_off: assert property (!StallE && !FlushE && FpInsnD && FsOff |=> IdExE.IllegaleInstructionE)
        else uvm_report_error("SVA_DECODE", "F opcode with FS Off was not flagged illegal");
    // Covers an F-extension instruction with FS Off flagged illegal.
    a_fs_off_cover: cover property (!StallE && !FlushE && FpInsnD && FsOff |=> IdExE.IllegaleInstructionE);
    // Covers a FLW issued while FS is Off.
    c_fs_off_flw: cover property (IfIdD.ValidD && FsOff && FpLoadD);
    // Covers a FSW issued while FS is Off.
    c_fs_off_fsw: cover property (IfIdD.ValidD && FsOff && FpStoreD);
endmodule
