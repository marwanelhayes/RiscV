// Used by decode_agent_pkg, decode_driver_pkg, decode_monitor_pkg, decode_predictor_pkg, decode_scoreboard_pkg, decode_seq_pkg, decode_subscriber_pkg and decode_interface.
package decode_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Used by decode_agent_pkg, decode_driver_pkg, decode_monitor_pkg, decode_predictor_pkg, decode_scoreboard_pkg, decode_seq_pkg, decode_subscriber_pkg and decode_interface.
    class decode_item extends uvm_sequence_item;

        rand logic rst;
        logic [FINAL_DATA_WIDTH-1:0] PCPlus4D = 0;
        rand logic [INSTR_WIDTH-1:0] InstructionD;
        rand logic ValidD;
        rand logic FetchExcD;
        rand exc_cause_t FetchExcCauseD;
        rand logic IsCompressedD;
        rand logic FetchExcHiD;
        rand gpr_t RdW;
        rand logic FlushE;
        rand logic StallE;
        rand logic RegWriteW;
        rand logic signed [FINAL_DATA_WIDTH-1:0] ResultW;
        rand fpr_t RdFW;
        rand logic [FINAL_FLP_WIDTH-1:0] FPUOutW;
        rand logic FPURegWriteW;
        rand logic [2:0] Frm;
        rand logic FsOff;
        rand bit legalish;

        gpr_t Rs1E;
        gpr_t Rs2E;
        gpr_t Rs1D;
        gpr_t Rs2D;
        gpr_t RdE;
        logic ValidE;
        logic FetchExcE;
        exc_cause_t FetchExcCauseE;
        logic IsCompressedE;
        logic FetchExcHiE;
        logic JumpE;
        logic JalrE;
        alu_operation_t ALUControlE;
        csr_t CsrOperationE;
        logic signed [FINAL_DATA_WIDTH-1:0] RD1E;
        logic signed [FINAL_DATA_WIDTH-1:0] RD2E;
        logic signed [FINAL_DATA_WIDTH-1:0] SignImmE;
        logic [FINAL_DATA_WIDTH-1:0] PCBranchE;
        csr_index_t CsrIndexE;
        logic [2:0] funct3E;
        logic [FINAL_DATA_WIDTH-1:0] PCPlus4E;
        logic RegWriteE;
        selector_t SelectorE;
        logic MemWriteE;
        logic MemReadE;
        logic BranchE;
        logic CsrAccessE;
        logic ALUSrcE;
        logic AuipcE;
        logic WordOpE;
        logic AmoE;
        amo_op_t AmoOpE;
        logic EcallE;
        logic EbreakE;
        logic MRetE;
        logic SRetE;
        logic WfiE;
        logic SFenceVmaE;
        logic IllegaleInstructionE;
        fpr_t RdFE;
        logic [FINAL_FLP_WIDTH-1:0] RD1FE;
        logic [FINAL_FLP_WIDTH-1:0] RD2FE;
        fpu_operation_t FPUControlE;
        flp_t FmtE;
        round_mode_t RoundModeE;
        logic FPURegWriteE;
        move_operation_t MoveOperationE;
        fpr_t Rs1FE;
        fpr_t Rs2FE;
        logic FPUValidE;
        fpr_t Rs1FD;
        fpr_t Rs2FD;
        fpr_t Rs3FD;
        fpr_t Rs3FE;
        logic [FINAL_FLP_WIDTH-1:0] RD3FE;
        logic FpReadsD;
        logic FpLoadE;
        logic FpStoreE;
        opcode_t opcode;

        bit chk_all = 1;
        bit chk_rs1 = 1;
        bit chk_rs2 = 1;
        bit chk_imm = 1;
        bit chk_tgt = 1;
        bit chk_alu = 1;
        bit chk_fp  = 1;
        bit chk_fp3 = 1;
        bit chk_csr = 1;

        `uvm_object_utils(decode_item)

        // Constructs the decode_item object with its name.
        function new (string name = "decode_item");
            super.new(name);
        endfunction: new

        constraint LowResetProb { rst dist {0:=5,1:=200}; }
        constraint ValidProb    { ValidD dist {0:=10,1:=90}; }
        constraint BubbleIsNop  { !ValidD -> (InstructionD == 32'h0000_0013); }
        constraint FetchFault
        {
            FetchExcD dist {0:=95, 1:=5};
            FetchExcD -> ValidD && (InstructionD == 32'h0000_0013);
            FetchExcHiD -> FetchExcD;
            FetchExcCauseD == InstrAccessFault;
        }
        constraint StallProb    { StallE dist {0:=85,1:=15}; }
        constraint LegalProb    { legalish dist {0:=15,1:=85}; }
        constraint FpStateProb  { FsOff dist {0:=85, 1:=15}; Frm dist {[3'd0:3'd4]:/60, [3'd5:3'd7]:/40}; }

        constraint ClaimedOpcodes
        {
            legalish -> opcode_t'(InstructionD[6:0]) inside {R_TYPE, I_TYPE, S_TYPE, B_TYPE, LOAD, JAL, JALR,
                                                            LUI, AUIPC, MISC_MEM, OP_IMM_32, OP_32, AMO, CSR, FLOATING_PT,
                                                            LOAD_FP, STORE_FP, FMADD, FMSUB, FNMSUB, FNMADD};
        }
        constraint MostlyLegalFields
        {
            if(legalish && (opcode_t'(InstructionD[6:0]) inside {R_TYPE, OP_32}))
                InstructionD[31:25] dist {7'b000_0000 := 40, 7'b010_0000 := 20, 7'b000_0001 := 30, [7'h02:7'h1F] := 10};
            if(legalish && (opcode_t'(InstructionD[6:0]) == CSR) && (InstructionD[14:12] == 3'b000))
                InstructionD[31:20] dist {12'h000 := 25, 12'h001 := 25, 12'h302 := 25, 12'h102 := 10, 12'h105 := 10, [12'h120:12'h13F] :/ 15, [12'h003:12'hFFF] :/ 15};
            if(legalish && (opcode_t'(InstructionD[6:0]) == CSR) && (InstructionD[14:12] == 3'b000) && (InstructionD[31:25] != 7'b0001001))
                InstructionD[19:7] dist {13'h0 := 85, [13'h1:13'h1FFF] :/ 15};
            if(legalish && (opcode_t'(InstructionD[6:0]) == CSR) && (InstructionD[14:12] == 3'b000) && (InstructionD[31:25] == 7'b0001001))
                InstructionD[11:7] dist {5'd0 := 70, [5'd1:5'd31] :/ 30};
            if(legalish && (opcode_t'(InstructionD[6:0]) == FLOATING_PT))
                InstructionD[31:25] inside {7'b000_0000, 7'b000_0100, 7'b000_1000, 7'b000_1100, 7'b010_1100,
                                            7'b001_0000, 7'b001_0100, 7'b110_0000, 7'b111_0000, 7'b101_0000,
                                            7'b110_1000, 7'b111_1000, 7'b111_1111,
                                            7'b000_0001, 7'b000_0101, 7'b000_1001, 7'b000_1101, 7'b010_1101,
                                            7'b001_0001, 7'b001_0101, 7'b110_0001, 7'b111_0001, 7'b101_0001,
                                            7'b110_1001, 7'b111_1001, 7'b010_0000, 7'b010_0001,
                                            7'b000_0010, 7'b110_0011};
            if(legalish && (opcode_t'(InstructionD[6:0]) inside {LOAD_FP, STORE_FP}))
                InstructionD[14:12] dist {3'b010 := 40, 3'b011 := 35, [3'b000:3'b001] :/ 10, [3'b100:3'b111] :/ 15};
            if(legalish && (opcode_t'(InstructionD[6:0]) inside {FMADD, FMSUB, FNMSUB, FNMADD}))
                InstructionD[26:25] dist {2'b00 := 45, 2'b01 := 30, [2'b10:2'b11] :/ 25};
            if(legalish && (opcode_t'(InstructionD[6:0]) == AMO))
                InstructionD[31:27] dist {[5'b00000:5'b00100] := 50, 5'b01000 := 10, 5'b01100 := 10, 5'b10000 := 10,
                                          5'b10100 := 10, 5'b11000 := 10, 5'b11100 := 10, [5'b00101:5'b00111] := 5};
            if(legalish && (opcode_t'(InstructionD[6:0]) == AMO))
                InstructionD[14:12] dist {3'b010 := 60, 3'b011 := 30, [3'b000:3'b001] := 5, [3'b100:3'b111] := 5};
            if(legalish && (opcode_t'(InstructionD[6:0]) == AMO) && (InstructionD[31:27] == 5'b00010))
                InstructionD[24:20] dist {5'd0 := 85, [5'd1:5'd31] := 15};
            if(legalish && (opcode_t'(InstructionD[6:0]) == FLOATING_PT))
                InstructionD[24:20] dist {5'd0 := 50, 5'd1 := 20, [5'd2:5'd31] := 30};
        }

        constraint ZeroRegProb { RdW dist {zero:=1, [ra:t6]:/31}; }

        constraint FlushEProb { FlushE dist {0:=80,1:=20}; }

        // Formats the item inputs and outputs as a printable string.
        virtual function string convert2str();
            opcode = opcode_t'(InstructionD[6:0]);
            return $sformatf("\tInputs: rst = %0d | PCPlus4D = %0h | Opcode = %s | InstructionD = %0h | ValidD = %0d | IsCompressedD = %0d | FetchExcHiD = %0d | RdW = %s | FlushE = %0d | StallE = %0d | RegWriteW = %0d | ResultW = %0h | RdFW = %s | FPUOutW = %0h | FPURegWriteW = %0d | Frm = %0d | FsOff = %0d \n
            Outputs: ValidE = %0d | IsCompressedE = %0d | FetchExcHiE = %0d | Rs1E = %s | Rs2E = %s | Rs1D = %s | Rs2D = %s | RdE = %s | JumpE = %0h | JalrE = %0h | ALUControlE = %s | 
            CsrOperationE = %s | RD1E = %0h | RD2E = %0h | SignImmE = %0h | PCBranchE = %0h | CsrIndexE = %s | 
            funct3E = %0h | PCPlus4E = %0h | RegWriteE = %0h | SelectorE = %s | MemWriteE = %0h | MemReadE = %0h | BranchE = %0h | 
            CsrAccessE = %0h | ALUSrcE = %0h | AuipcE = %0h | WordOpE = %0h | EcallE = %0h | EbreakE = %0h | MRetE =  %0h | SRetE = %0h | WfiE = %0h | IllegaleInstructionE = %0h |
            RdFE = %s | RD1FE = %0h | RD2FE = %0h | FPUControlE = %s | FmtE = %s | RoundModeE %s | FPURegWriteE = %0h | 
            MoveOperationE = %s | Rs1FE = %s | Rs2FE = %s | FPUValidE = %0h |
            Rs1FD = %s | Rs2FD = %s | Rs3FD = %s | Rs3FE = %s | RD3FE = %0h | FpReadsD = %0h | FpLoadE = %0h | FpStoreE = %0h",
            rst,PCPlus4D,opcode.name(),InstructionD,ValidD,IsCompressedD,FetchExcHiD,RdW.name(),FlushE,StallE,RegWriteW,ResultW,RdFW.name(),FPUOutW,FPURegWriteW,Frm,FsOff,
            ValidE, IsCompressedE, FetchExcHiE, Rs1E.name(), Rs2E.name(), Rs1D.name(), Rs2D.name(), RdE.name(), JumpE, JalrE, ALUControlE.name(), CsrOperationE.name(),
            RD1E, RD2E, SignImmE, PCBranchE, CsrIndexE.name(), funct3E, PCPlus4E, RegWriteE, SelectorE.name(), MemWriteE, MemReadE,
            BranchE, CsrAccessE, ALUSrcE, AuipcE, WordOpE, EcallE, EbreakE, MRetE, SRetE, WfiE, IllegaleInstructionE, RdFE.name(), RD1FE, RD2FE,
            FPUControlE.name(), FmtE.name(), RoundModeE.name(), FPURegWriteE, MoveOperationE.name(), Rs1FE.name(), Rs2FE.name(), FPUValidE,
            Rs1FD.name(), Rs2FD.name(), Rs3FD.name(), Rs3FE.name(), RD3FE, FpReadsD, FpLoadE, FpStoreE);
        endfunction: convert2str

        // Advances PCPlus4D by the instruction length after randomization.
        function void post_randomize;
            PCPlus4D = PCPlus4D + (IsCompressedD ? 2 : 4);
        endfunction: post_randomize

        // Compares one field against its expected value and reports a mismatch, returning 1 on a match.
        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // this = actual, rhs = expected (carries the compare masks)
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            decode_item e;
            bit ok;
            if(!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a decode_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            ok &= chk("Rs1D", Rs1D, e.Rs1D) & chk("Rs2D", Rs2D, e.Rs2D);
            ok &= chk("ValidE", ValidE, e.ValidE);
            ok &= chk("FetchExcE", FetchExcE, e.FetchExcE) & chk("FetchExcCauseE", FetchExcCauseE, e.FetchExcCauseE);
            ok &= chk("IsCompressedE", IsCompressedE, e.IsCompressedE) & chk("FetchExcHiE", FetchExcHiE, e.FetchExcHiE);
            ok &= chk("PCPlus4E", PCPlus4E, e.PCPlus4E);
            ok &= chk("IllegaleInstructionE", IllegaleInstructionE, e.IllegaleInstructionE);
            ok &= chk("WfiE", WfiE, e.WfiE);
            ok &= chk("SFenceVmaE", SFenceVmaE, e.SFenceVmaE);
            ok &= chk("Rs1FD", Rs1FD, e.Rs1FD) & chk("Rs2FD", Rs2FD, e.Rs2FD) & chk("Rs3FD", Rs3FD, e.Rs3FD);
            ok &= chk("FpReadsD", FpReadsD, e.FpReadsD);
            if(e.chk_all)
            begin
                ok &= chk("RdE", RdE, e.RdE) & chk("RegWriteE", RegWriteE, e.RegWriteE);
                ok &= chk("SelectorE", SelectorE, e.SelectorE) & chk("MemWriteE", MemWriteE, e.MemWriteE);
                ok &= chk("MemReadE", MemReadE, e.MemReadE) & chk("BranchE", BranchE, e.BranchE);
                ok &= chk("JumpE", JumpE, e.JumpE) & chk("JalrE", JalrE, e.JalrE);
                ok &= chk("ALUSrcE", ALUSrcE, e.ALUSrcE) & chk("AuipcE", AuipcE, e.AuipcE);
                ok &= chk("WordOpE", WordOpE, e.WordOpE) & chk("CsrAccessE", CsrAccessE, e.CsrAccessE);
                ok &= chk("AmoE", AmoE, e.AmoE);
                if(e.AmoE)
                    ok &= chk("AmoOpE", AmoOpE, e.AmoOpE);
                ok &= chk("EcallE", EcallE, e.EcallE) & chk("EbreakE", EbreakE, e.EbreakE) & chk("MRetE", MRetE, e.MRetE) & chk("SRetE", SRetE, e.SRetE);
                ok &= chk("FPURegWriteE", FPURegWriteE, e.FPURegWriteE) & chk("FPUValidE", FPUValidE, e.FPUValidE);
                ok &= chk("funct3E", funct3E, e.funct3E);
                ok &= chk("FpLoadE", FpLoadE, e.FpLoadE) & chk("FpStoreE", FpStoreE, e.FpStoreE);
                if(e.chk_rs1)
                    ok &= chk("Rs1E", Rs1E, e.Rs1E) & chk("RD1E", RD1E, e.RD1E);
                if(e.chk_rs2)
                    ok &= chk("Rs2E", Rs2E, e.Rs2E) & chk("RD2E", RD2E, e.RD2E);
                if(e.chk_imm)
                    ok &= chk("SignImmE", SignImmE, e.SignImmE);
                if(e.chk_tgt)
                    ok &= chk("PCBranchE", PCBranchE, e.PCBranchE);
                if(e.chk_alu)
                    ok &= chk("ALUControlE", ALUControlE, e.ALUControlE);
                if(e.chk_csr)
                    ok &= chk("CsrOperationE", CsrOperationE, e.CsrOperationE) & chk("CsrIndexE", CsrIndexE, e.CsrIndexE);
                if(e.chk_fp)
                begin
                    ok &= chk("FPUControlE", FPUControlE, e.FPUControlE) & chk("MoveOperationE", MoveOperationE, e.MoveOperationE);
                    ok &= chk("RoundModeE", RoundModeE, e.RoundModeE) & chk("RdFE", RdFE, e.RdFE);
                    if(e.FPUValidE)
                        ok &= chk("FmtE", FmtE, e.FmtE);
                    ok &= chk("Rs1FE", Rs1FE, e.Rs1FE) & chk("Rs2FE", Rs2FE, e.Rs2FE);
                    ok &= chk("RD1FE", RD1FE, e.RD1FE) & chk("RD2FE", RD2FE, e.RD2FE);
                end
                if(e.chk_fp3)
                    ok &= chk("Rs3FE", Rs3FE, e.Rs3FE) & chk("RD3FE", RD3FE, e.RD3FE);
            end
            return ok;
        endfunction:do_compare

        // Copies all fields from another decode_item.
        virtual function void do_copy (uvm_object rhs);
            decode_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a decode_item")
                return;
            end
            super.do_copy(rhs);
            copy_inputs(rhs);
            this.Rs1E                 = other.Rs1E;
            this.Rs2E                 = other.Rs2E;
            this.Rs1D                 = other.Rs1D;
            this.Rs2D                 = other.Rs2D;
            this.RdE                  = other.RdE;
            this.ValidE               = other.ValidE;
            this.FetchExcE            = other.FetchExcE;
            this.FetchExcCauseE       = other.FetchExcCauseE;
            this.IsCompressedE        = other.IsCompressedE;
            this.FetchExcHiE          = other.FetchExcHiE;
            this.JumpE                = other.JumpE;
            this.JalrE                = other.JalrE;
            this.ALUControlE          = other.ALUControlE;
            this.CsrOperationE        = other.CsrOperationE;
            this.RD1E                 = other.RD1E;
            this.RD2E                 = other.RD2E;
            this.SignImmE             = other.SignImmE;
            this.PCBranchE            = other.PCBranchE;
            this.CsrIndexE            = other.CsrIndexE;
            this.funct3E              = other.funct3E;
            this.PCPlus4E             = other.PCPlus4E;
            this.RegWriteE            = other.RegWriteE;
            this.SelectorE            = other.SelectorE;
            this.MemWriteE            = other.MemWriteE;
            this.MemReadE             = other.MemReadE;
            this.BranchE              = other.BranchE;
            this.CsrAccessE           = other.CsrAccessE;
            this.ALUSrcE              = other.ALUSrcE;
            this.AuipcE               = other.AuipcE;
            this.WordOpE              = other.WordOpE;
            this.AmoE                 = other.AmoE;
            this.AmoOpE               = other.AmoOpE;
            this.EcallE               = other.EcallE;
            this.EbreakE              = other.EbreakE;
            this.MRetE                = other.MRetE;
            this.SRetE                = other.SRetE;
            this.WfiE                 = other.WfiE;
            this.SFenceVmaE           = other.SFenceVmaE;
            this.IllegaleInstructionE = other.IllegaleInstructionE;
            this.RdFE                 = other.RdFE;
            this.RD1FE                = other.RD1FE;
            this.RD2FE                = other.RD2FE;
            this.FPUControlE          = other.FPUControlE;
            this.FmtE                 = other.FmtE;
            this.RoundModeE           = other.RoundModeE;
            this.FPURegWriteE         = other.FPURegWriteE;
            this.MoveOperationE       = other.MoveOperationE;
            this.Rs1FE                = other.Rs1FE;
            this.Rs2FE                = other.Rs2FE;
            this.FPUValidE            = other.FPUValidE;
            this.Rs1FD                = other.Rs1FD;
            this.Rs2FD                = other.Rs2FD;
            this.Rs3FD                = other.Rs3FD;
            this.Rs3FE                = other.Rs3FE;
            this.RD3FE                = other.RD3FE;
            this.FpReadsD             = other.FpReadsD;
            this.FpLoadE              = other.FpLoadE;
            this.FpStoreE             = other.FpStoreE;
            this.chk_all              = other.chk_all;
            this.chk_rs1              = other.chk_rs1;
            this.chk_rs2              = other.chk_rs2;
            this.chk_imm              = other.chk_imm;
            this.chk_tgt              = other.chk_tgt;
            this.chk_alu              = other.chk_alu;
            this.chk_fp               = other.chk_fp;
            this.chk_fp3              = other.chk_fp3;
            this.chk_csr              = other.chk_csr;
        endfunction:do_copy

        // Copies only the input fields from another decode_item.
        virtual function void copy_inputs (uvm_object rhs);
            decode_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a decode_item")
                return;
            end
            this.rst          = other.rst;
            this.PCPlus4D     = other.PCPlus4D;
            this.InstructionD = other.InstructionD;
            this.ValidD       = other.ValidD;
            this.FetchExcD    = other.FetchExcD;
            this.FetchExcCauseD = other.FetchExcCauseD;
            this.IsCompressedD = other.IsCompressedD;
            this.FetchExcHiD  = other.FetchExcHiD;
            this.RdW          = other.RdW;
            this.FlushE       = other.FlushE;
            this.StallE       = other.StallE;
            this.RegWriteW    = other.RegWriteW;
            this.ResultW      = other.ResultW;
            this.RdFW         = other.RdFW;
            this.FPUOutW      = other.FPUOutW;
            this.FPURegWriteW = other.FPURegWriteW;
            this.Frm          = other.Frm;
            this.FsOff        = other.FsOff;
        endfunction:copy_inputs

    endclass: decode_item

endpackage:decode_item_pkg
