// =============================================================================
// hazard_unit.sv
// -----------------------------------------------------------------------------
// Hazard detection and forwarding unit for RISC-V 5-stage pipeline.
//
// Responsibilities:
//   - Detect load-use hazards (stall F/D, bubble into EX)
//   - Hold an FP instruction (or a divide, folded into FPUValidE at the
//     top) in EX until its unit is done (stall F/D/EX, bubble into MEM)
//   - Hold the instruction after a WFI in EX until an interrupt is pending
//     (stall F/D/EX, bubble into MEM)
//   - Freeze every stage during cache misses, FENCE.I maintenance or a page
//     walk; hold F/D (bubble into EX) while an ITLB miss waits for MEM to
//     drain its memory instruction
//   - Generate forwarding selects for GPR operands (MEM before WB)
//   - Generate forwarding selects for FPR operands (f0 included)
//   - Generate pipeline flush signals for redirects and traps
//
// EX redirects and fence issue are qualified by EX advance. FENCE.I restarts
// fetch after cache maintenance in MEM.
// =============================================================================
import shared_pkg::*;

module hazard_unit 
(
    // ─── Execute stage register indices ───────────────────────────────────────
    input   gpr_t Rs1E,               // Source register 1 (execute)
    input   gpr_t Rs2E,               // Source register 2 (execute)
    input   gpr_t RdE,                // Destination register (execute)

    // ─── Decode stage register indices ────────────────────────────────────────
    input   gpr_t Rs1D,               // Source register 1 (decode, x0 if unused)
    input   gpr_t Rs2D,               // Source register 2 (decode, x0 if unused)

    // ─── Memory/Write-back register indices ───────────────────────────────────
    input   gpr_t RdM,                // Destination register (memory)
    input   gpr_t RdW,                // Destination register (writeback)

    // ─── Register write enables ───────────────────────────────────────────────
    input   logic RegWriteM,          // GPR write enable (memory)
    input   logic RegWriteW,          // GPR write enable (writeback)

    // ─── Control signals ───────────────────────────────────────────────────────
    input   selector_t SelectorE,     // Write-back select (execute)
    input   logic PCSrcE,            // Taken branch/jump redirect
    input   logic TrapIsSet,         // Trap/MRET redirect
    input   logic TrapTakenM,        // M instruction takes an exception or interrupt
    input   logic SerializeM,        // Refetch after a committed CSR instruction or WFI
    input   logic FenceIFlush,       // Bubble younger instructions on fence issue and restart

    // ─── FPR indices ───────────────────────────────────────────────────────────
    input   fpr_t RdFM,              // FPR destination (memory)
    input   fpr_t RdFW,              // FPR destination (writeback)
    input   fpr_t Rs1FE,             // FPR source 1 (execute)
    input   fpr_t Rs2FE,             // FPR source 2 (execute)
    input   fpr_t Rs3FE,             // FPR source 3 (execute)
    input   fpr_t RdFE,              // FPR destination (execute)
    input   fpr_t Rs1FD,             // FPR source 1 (decode)
    input   fpr_t Rs2FD,             // FPR source 2 (decode)
    input   fpr_t Rs3FD,             // FPR source 3 (decode)
    input   logic FpLoadE,           // FLW in execute
    input   logic FpReadsD,          // Decode instruction reads an FPR

    // ─── FPR write enables ───────────────────────────────────────────────────
    input   logic FPURegWriteM,      // FPR write enable (memory)
    input   logic FPURegWriteW,      // FPR write enable (writeback)

    // ─── FPU status ───────────────────────────────────────────────────────────
    input   logic FPUValidE,         // FP instruction (or waiting divide) in EX
    input   logic FPUDoneE,          // FPU result valid this cycle
    input   logic WfiStallE,         // After WFI, no interrupt pending: hold EX

    // ─── Cache status ───────────────────────────────────────────────────────────
    input   logic ICacheHit,         // Instruction cache hit
    input   logic DCacheHit,         // Data cache hit
    input   logic FenceIBusyM,       // FENCE.I maintenance in progress
    input   logic PTWBusy,           // Page walk in progress or starting
    input   logic ITLBWaitF,         // ITLB miss waits until MEM holds no memory instruction

    // ─── Forwarding outputs ───────────────────────────────────────────────────
    output  logic [2:0] ForwardAE,    // GPR operand A forward select
    output  logic [2:0] ForwardBE,    // GPR operand B forward select
    output  logic [1:0] ForwardFloatingAE,  // FPR operand A forward select
    output  logic [1:0] ForwardFloatingBE,  // FPR operand B forward select
    output  logic [1:0] ForwardFloatingCE,  // FPR operand C forward select (rs3)

    // ─── Pipeline control outputs ─────────────────────────────────────────────
    output  logic StallF,            // Hold the PC
    output  logic StallD,            // Hold IF/ID
    output  logic StallE,            // Hold ID/EX (EX instruction does not advance)
    output  logic StallM,            // Hold EX/MEM
    output  logic StallW,            // Hold MEM/WB
    output  logic FlushD,            // Bubble into IF/ID
    output  logic FlushE,            // Bubble into ID/EX
    output  logic FlushM,            // Bubble into EX/MEM
    output  logic FlushW             // Bubble into MEM/WB
);

    // ─── Internal registers – hazard detection flags ─────────────────────────
    logic LWStall,FPUStall,MemStall,FpLoadStall;

    // ─── Load-Use hazard detection ───────────────────────────────────────────
    always_comb 
    begin
        LWStall = 1'b0;
        if ((SelectorE == MemToReg) && (RdE != zero) && ((RdE == Rs1D) || (RdE == Rs2D))) 
        begin
            LWStall = 1'b1;    // Load result not yet available
        end
        // FLW data reaches the FPR file in W: one bubble, then the consumer forwards from W (f0 is real)
        FpLoadStall = FpLoadE && FpReadsD && ((RdFE == Rs1FD) || (RdFE == Rs2FD) || (RdFE == Rs3FD));
        if (FpLoadStall)
        begin
            LWStall = 1'b1;
        end
    end

    // ─── FPU busy hazard detection ───────────────────────────────────────────
    always_comb
    begin
        FPUStall = FPUValidE && !FPUDoneE;    // FP op or divide waits in EX for its result
        MemStall = !ICacheHit || !DCacheHit || FenceIBusyM || PTWBusy;
    end

    // ─── GPR operand A forwarding (youngest producer first) ─────────────────
    always_comb
    begin
        ForwardAE = 3'b000; 
        if (RegWriteM && (RdM != zero) && (RdM == Rs1E)) 
        begin
            ForwardAE = 3'b010;    // Forward from MEM stage
        end
        else if (RegWriteW && (RdW != zero) && (RdW == Rs1E)) 
        begin
            ForwardAE = 3'b001;    // Forward from WB stage
        end
    end

    // ─── GPR operand B forwarding ────────────────────────────────────────────
    always_comb
    begin
        ForwardBE = 3'b000;
        if (RegWriteM && (RdM != zero) && (RdM == Rs2E)) 
        begin
            ForwardBE = 3'b010;
        end
        else if (RegWriteW && (RdW != zero) && (RdW == Rs2E)) 
        begin
            ForwardBE = 3'b001;
        end
    end

    // ─── FPR operand A forwarding (f0 is a real register) ───────────────────
    always_comb
    begin
        ForwardFloatingAE = 2'b00;
        if (FPURegWriteM && (RdFM == Rs1FE)) 
        begin
            ForwardFloatingAE = 2'b10;
        end
        else if (FPURegWriteW && (RdFW == Rs1FE)) 
        begin
            ForwardFloatingAE = 2'b01;
        end 
    end

    // ─── FPR operand B forwarding ────────────────────────────────────────────
    always_comb
    begin
        ForwardFloatingBE = 2'b00;
        if (FPURegWriteM && (RdFM == Rs2FE)) 
        begin
            ForwardFloatingBE = 2'b10;
        end
        else if (FPURegWriteW && (RdFW == Rs2FE)) 
        begin
            ForwardFloatingBE = 2'b01;
        end 
    end
        
    // ─── FPR operand C forwarding (rs3) ──────────────────────────────────────
    always_comb
    begin
        ForwardFloatingCE = 2'b00;
        if (FPURegWriteM && (RdFM == Rs3FE)) 
        begin
            ForwardFloatingCE = 2'b10;
        end
        else if (FPURegWriteW && (RdFW == Rs3FE)) 
        begin
            ForwardFloatingCE = 2'b01;
        end 
    end

    // ─── Pipeline stall and flush generation ────────────────────────────────
    always_comb
    begin
        StallF = MemStall || FPUStall || WfiStallE || LWStall || ITLBWaitF;
        StallD = MemStall || FPUStall || WfiStallE || LWStall || ITLBWaitF;
        StallE = MemStall || FPUStall || WfiStallE;
        StallM = MemStall;
        StallW = MemStall;
        FlushM = TrapIsSet || SerializeM || ((FPUStall || WfiStallE) && !MemStall);
    end

    always_comb
    begin
        FlushW = TrapTakenM;
        FlushD = PCSrcE || TrapIsSet || SerializeM || FenceIFlush;
        FlushE = FlushD || ((LWStall || ITLBWaitF) && !StallE);
    end
endmodule
