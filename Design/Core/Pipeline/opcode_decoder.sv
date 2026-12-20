import shared_pkg::*;

// Instantiated in risc_control_unit as opdec.
module opcode_decoder 
#(
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int DATA_WIDTH = 32
)
(
    input opcode_t opcode,
    input [2:0] funct3,
    input amo_op_t funct5,
    input gpr_t Rs2,
    input csr_t CsrOperation,

    output logic [ALU_SUB_CONTROL_WIDTH-1:0] ALUControl,
    output logic Jump,
    output logic Jalr,
    output logic Branch,
    output logic Immediate,
    output logic Upper,
    output logic Auipc,
    output logic MemWrite,
    output logic MemRead,
    output selector_t Selector,
    output logic ALUSrc,
    output logic CsrAccess,
    output logic RegWrite,
    output logic Store,
    output logic WordOp,
    output logic Amo,
    output logic FenceI,
    output logic MMode,
    output logic IllegaleInstruction,
    output logic FPU,
    output logic FpLoad,
    output logic FpStore
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    logic IllegalAmoOp;

    // Decodes the opcode into the ALU, memory, branch, jump, CSR and AMO controls and flags illegal encodings.
    always_comb
    begin
        ALUControl = 2'b11;
        Jump = 1'b0;
        Jalr = 1'b0;
        Branch = 1'b0;
        Immediate = 1'b0;
        Upper = 1'b0;
        Auipc = 1'b0;
        MemWrite = 1'b0;
        MemRead = 1'b0;
        Selector = ALUToReg;
        ALUSrc = 1'b0;
        RegWrite = 1'b0;
        Store = 1'b0;
        WordOp = 1'b0;
        Amo = 1'b0;
        FenceI = 1'b0;
        CsrAccess = 1'b0;
        MMode = 1'b0;
        FPU = 1'b0;
        FpLoad = 1'b0;
        FpStore = 1'b0;
        IllegalAmoOp = !((funct5 inside {AMO_ADD, AMO_SWAP, AMO_LR, AMO_SC, AMO_XOR, AMO_OR,AMO_AND, AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU}));
        IllegaleInstruction = 1'b1;

        // Selects the controls of each major opcode.
        case(opcode)
            R_TYPE: 
            begin
                ALUControl = 2'b10;
                RegWrite = 1'b1;
                Selector = ALUToReg;
                IllegaleInstruction = 1'b0;
            end
            LOAD: 
            begin
                Selector = MemToReg;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                MemRead = 1'b1;
                // Checks the load funct3 and flags illegal widths.
                case(load_store_t'(funct3))
                    B, HW, W, BU, HWU:  IllegaleInstruction = 1'b0;
                    D, WU:              IllegaleInstruction = !IS_RV64;
                    default:            IllegaleInstruction = 1'b1;
                endcase
            end
            S_TYPE: 
            begin
                MemWrite = 1'b1;
                ALUSrc = 1'b1;
                Store = 1'b1;
                // Checks the store funct3 and flags illegal widths.
                case(load_store_t'(funct3))
                    B, HW, W:   IllegaleInstruction = 1'b0;
                    D:          IllegaleInstruction = !IS_RV64;
                    default:    IllegaleInstruction = 1'b1;
                endcase
            end
            B_TYPE: 
            begin
                ALUControl = 2'b00;
                Branch = 1'b1;
                IllegaleInstruction = (funct3 == 3'b010) || (funct3 == 3'b011);
            end
            I_TYPE: 
            begin
                ALUControl = 2'b01;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                IllegaleInstruction = 1'b0;
            end
            OP_IMM_32: 
            begin
                ALUControl = 2'b01;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                WordOp = 1'b1;
                IllegaleInstruction = !IS_RV64;
            end
            OP_32: 
            begin
                ALUControl = 2'b10;
                RegWrite = 1'b1;
                WordOp = 1'b1;
                IllegaleInstruction = !IS_RV64;
            end
            LUI: 
            begin
                Upper = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                IllegaleInstruction = 1'b0;
            end
            AUIPC: 
            begin
                Upper = 1'b1;
                Auipc = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                IllegaleInstruction = 1'b0;
            end
            JAL: 
            begin
                Jump = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                Selector = PCToReg;
                IllegaleInstruction = 1'b0;
            end
            JALR: 
            begin
                Jump = 1'b1;
                Jalr = 1'b1;
                ALUSrc = 1'b1;
                Immediate = 1'b1;
                RegWrite = 1'b1;
                Selector = PCToReg;
                IllegaleInstruction = (funct3 != 3'b000);
            end
            AMO:
            begin
                Amo = 1'b1;
                Selector = MemToReg;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                MemRead = (funct5 != AMO_SC);
                MemWrite = (funct5 != AMO_LR);
                IllegaleInstruction = !((load_store_t'(funct3) == W) || (IS_RV64 && (load_store_t'(funct3) == D))) || IllegalAmoOp || ((funct5 == AMO_LR) && (Rs2 != zero));
            end
            MISC_MEM: 
            begin
                FenceI = (funct3 == 3'b001);
                IllegaleInstruction = (funct3 != 3'b000) && !FenceI;
            end
            CSR: 
            begin
                if(CsrOperation == system) 
                begin
                    MMode = 1'b1;
                    IllegaleInstruction = 1'b0;
                end
                else if(funct3 != 3'b100)
                begin
                    CsrAccess = 1'b1;
                    RegWrite = 1'b1;
                    Selector = CSRToReg;
                    IllegaleInstruction = 1'b0;
                end
            end
            FLOATING_PT:
            begin
                IllegaleInstruction = 1'b0;
                FPU = 1'b1;
            end
            LOAD_FP:
            begin
                MemRead = 1'b1;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                Selector = MemToReg;
                FpLoad = 1'b1;
                IllegaleInstruction = !((load_store_t'(funct3) == W) || (load_store_t'(funct3) == D));
            end
            STORE_FP:
            begin
                MemWrite = 1'b1;
                ALUSrc = 1'b1;
                Store = 1'b1;
                FpStore = 1'b1;
                IllegaleInstruction = !((load_store_t'(funct3) == W) || (load_store_t'(funct3) == D));
            end
            FMADD, FMSUB, FNMSUB, FNMADD:
            begin
                FPU = 1'b1;
                IllegaleInstruction = 1'b0;
            end
        endcase
    end
endmodule
