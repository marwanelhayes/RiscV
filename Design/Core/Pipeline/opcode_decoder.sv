// =============================================================================
// opcode_decoder.sv
// -----------------------------------------------------------------------------
// Opcode decoder for RISC-V processor.
//
// Responsibilities:
//   - Decode opcode field to generate control signals
//   - Identify instruction type (R, I, S, B, U, J)
//   - Generate ALU sub-operation code
//   - Handle special instructions (CSR, FPU, jumps, branches, atomics)
// =============================================================================
import shared_pkg::*;

module opcode_decoder 
#(
    parameter int ALU_SUB_CONTROL_WIDTH = 2,
    parameter int DATA_WIDTH = 32   // XLEN: RV64-only opcodes are illegal at 32
)
(
    // ─── Instruction input ───────────────────────────────────────────────────
    input opcode_t opcode,           // Opcode field
    input [2:0] funct3,              // Function field 3 (size / variant)
    input amo_op_t funct5,           // AMO function field (bits 31:27)
    input gpr_t Rs2,                 // rs2 field (must be x0 for LR)
    input csr_t CsrOperation,        // CSR operation type

    // ─── Control signal outputs ───────────────────────────────────────────────
    output logic [ALU_SUB_CONTROL_WIDTH-1:0] ALUControl,  // ALU operation
    output logic Jump,              // Jump instruction flag
    output logic Jalr,              // Jump target comes from rs1 (JALR)
    output logic Branch,            // Branch instruction flag
    output logic Immediate,         // I-type immediate present flag
    output logic Upper,             // U-type immediate present flag (LUI/AUIPC)
    output logic Auipc,             // Operand A is the PC (AUIPC)
    output logic MemWrite,          // Memory write enable
    output logic MemRead,           // Memory read enable (loads)
    output selector_t Selector,     // Write-back data select
    output logic ALUSrc,            // ALU operand B select
    output logic CsrAccess,         // CSR access enable
    output logic RegWrite,          // Register write enable
    output logic Store,             // Store instruction flag
    output logic WordOp,            // RV64 32-bit operation (OP-IMM-32 / OP-32)
    output logic Amo,               // A extension instruction (LR, SC, AMO*)
    output logic FenceI,            // Instruction-fetch fence
    output logic MMode,             // Machine mode flag
    output logic IllegaleInstruction,  // Illegal instruction flag
    output logic FPU,               // FPU instruction flag
    output logic FpLoad,            // FLW
    output logic FpStore            // FSW
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    logic IllegalAmoOp;  // Flag for illegal AMO operation (funct5)

    // ─── Main opcode decoding logic ──────────────────────────────────────────
    always_comb
    begin
        // Default values (NOP-like state)
        ALUControl = 2'b11;    // Default to ADD operation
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
        // Check for illegal AMO operation
        IllegalAmoOp = !((funct5 inside {AMO_ADD, AMO_SWAP, AMO_LR, AMO_SC, AMO_XOR, AMO_OR,AMO_AND, AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU}));
        IllegaleInstruction = 1'b1;    // Assume illegal until proven valid

        case(opcode)
            // ── R-type: Register-register operations ─────────────────────────
            R_TYPE: 
            begin
                ALUControl = 2'b10;
                RegWrite = 1'b1;
                Selector = ALUToReg;
                IllegaleInstruction = 1'b0;    // funct7 checked by the ALU decoder
            end
            // ── Load: Load from memory ────────────────────────────────────────
            LOAD: 
            begin
                Selector = MemToReg;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                MemRead = 1'b1;
                case(load_store_t'(funct3))
                    B, HW, W, BU, HWU:  IllegaleInstruction = 1'b0;
                    D, WU:              IllegaleInstruction = !IS_RV64;
                    default:            IllegaleInstruction = 1'b1;
                endcase
            end
            // ── S-type: Store to memory ───────────────────────────────────────
            S_TYPE: 
            begin
                MemWrite = 1'b1;
                ALUSrc = 1'b1;
                Store = 1'b1;
                case(load_store_t'(funct3))
                    B, HW, W:   IllegaleInstruction = 1'b0;
                    D:          IllegaleInstruction = !IS_RV64;
                    default:    IllegaleInstruction = 1'b1;
                endcase
            end
            // ── B-type: Branch operations ─────────────────────────────────────
            B_TYPE: 
            begin
                ALUControl = 2'b00;
                Branch = 1'b1;
                IllegaleInstruction = (funct3 == 3'b010) || (funct3 == 3'b011);
            end
            // ── I-type: Immediate operations ──────────────────────────────────
            I_TYPE: 
            begin
                ALUControl = 2'b01;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                IllegaleInstruction = 1'b0;    // Shift encodings checked by the ALU decoder
            end
            // ── OP-IMM-32: RV64 word immediate operations ─────────────────────
            OP_IMM_32: 
            begin
                ALUControl = 2'b01;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                WordOp = 1'b1;
                IllegaleInstruction = !IS_RV64;
            end
            // ── OP-32: RV64 word register operations ──────────────────────────
            OP_32: 
            begin
                ALUControl = 2'b10;
                RegWrite = 1'b1;
                WordOp = 1'b1;
                IllegaleInstruction = !IS_RV64;
            end
            // ── LUI / AUIPC: Upper immediate ──────────────────────────────────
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
            // ── JAL: Jump and Link ────────────────────────────────────────────
            JAL: 
            begin
                Jump = 1'b1;
                ALUSrc = 1'b1;
                RegWrite = 1'b1;
                Selector = PCToReg;
                IllegaleInstruction = 1'b0;
            end
            // ── JALR: Jump and Link Register ──────────────────────────────────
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
            // ── AMO: LR / SC / AMO*.W (.D on RV64) ────────────────────────────
            // Address = rs1 (no immediate: ALUSrc with a zero immediate), data
            // = rs2, result through the load path. LR only reads, SC only
            // writes, AMO* read and write. aq/rl are ignored (in-order hart).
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
            // ── MISC-MEM: FENCE and FENCE.I ─────────────────────────────────
            MISC_MEM: 
            begin
                FenceI = (funct3 == 3'b001);
                IllegaleInstruction = (funct3 != 3'b000) && !FenceI;
            end
            // ── CSR: Control and Status Registers ─────────────────────────────
            CSR: 
            begin
                if(CsrOperation == system) 
                begin
                    MMode = 1'b1;    // ECALL, EBREAK, MRET, WFI (checked in decode)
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
            // ── Floating-Point operations ──────────────────────────────────────
            FLOATING_PT:
            begin
                IllegaleInstruction = 1'b0;    // Encoding checked by the FPU decoder
                FPU = 1'b1;
            end
            // ── FLW: single-precision load (FLD needs D, Unpriv §20.5) ────────
            LOAD_FP:
            begin
                MemRead = 1'b1;
                Immediate = 1'b1;
                ALUSrc = 1'b1;
                Selector = MemToReg;
                FpLoad = 1'b1;
                IllegaleInstruction = (load_store_t'(funct3) != W);
            end
            // ── FSW: single-precision store ───────────────────────────────────
            STORE_FP:
            begin
                MemWrite = 1'b1;
                ALUSrc = 1'b1;
                Store = 1'b1;
                FpStore = 1'b1;
                IllegaleInstruction = (load_store_t'(funct3) != W);
            end
            // ── Fused multiply-add: fmt and rm checked by the FPU decoder ─────
            FMADD, FMSUB, FNMSUB, FNMADD:
            begin
                FPU = 1'b1;
                IllegaleInstruction = 1'b0;
            end
        endcase
    end
endmodule
