import shared_pkg::*;

// Instantiated in riscv_processor as Hazard and in hazard_top as DUT.
module hazard_unit 
(
    input   gpr_t Rs1E,
    input   gpr_t Rs2E,
    input   gpr_t RdE,

    input   gpr_t Rs1D,
    input   gpr_t Rs2D,

    input   gpr_t RdM,
    input   gpr_t RdW,

    input   logic RegWriteM,
    input   logic RegWriteW,

    input   selector_t SelectorE,
    input   logic PCSrcE,
    input   logic TrapIsSet,
    input   logic TrapTakenM,
    input   logic SerializeM,
    input   logic FenceIFlush,

    input   fpr_t RdFM,
    input   fpr_t RdFW,
    input   fpr_t Rs1FE,
    input   fpr_t Rs2FE,
    input   fpr_t Rs3FE,
    input   fpr_t RdFE,
    input   fpr_t Rs1FD,
    input   fpr_t Rs2FD,
    input   fpr_t Rs3FD,
    input   logic FpLoadE,
    input   logic FpReadsD,

    input   logic FPURegWriteM,
    input   logic FPURegWriteW,

    input   logic FPUValidE,
    input   logic FPUDoneE,
    input   logic WfiStallE,

    input   logic ICacheHit,
    input   logic DCacheHit,
    input   logic FenceIBusyM,
    input   logic PTWBusy,
    input   logic ITLBWaitF,

    output  logic [2:0] ForwardAE,
    output  logic [2:0] ForwardBE,
    output  logic [1:0] ForwardFloatingAE,
    output  logic [1:0] ForwardFloatingBE,
    output  logic [1:0] ForwardFloatingCE,

    output  logic StallF,
    output  logic StallD,
    output  logic StallE,
    output  logic StallM,
    output  logic StallW,
    output  logic FlushD,
    output  logic FlushE,
    output  logic FlushM,
    output  logic FlushW
);

    logic LWStall,FPUStall,MemStall,FpLoadStall;

    // Detects a load-use hazard when the instruction in E loads a register that the instruction in D reads.
    always_comb 
    begin
        LWStall = 1'b0;
        if ((SelectorE == MemToReg) && (RdE != zero) && ((RdE == Rs1D) || (RdE == Rs2D))) 
        begin
            LWStall = 1'b1;
        end
        FpLoadStall = FpLoadE && FpReadsD && ((RdFE == Rs1FD) || (RdFE == Rs2FD) || (RdFE == Rs3FD));
        if (FpLoadStall)
        begin
            LWStall = 1'b1;
        end
    end

    // Derives the FPU busy, memory and cache stalls.
    always_comb
    begin
        FPUStall = FPUValidE && !FPUDoneE;
        MemStall = !ICacheHit || !DCacheHit || FenceIBusyM || PTWBusy;
    end

    // Selects the forwarding source of GPR operand A, with the youngest producer first.
    always_comb
    begin
        ForwardAE = 3'b000; 
        if (RegWriteM && (RdM != zero) && (RdM == Rs1E)) 
        begin
            ForwardAE = 3'b010;
        end
        else if (RegWriteW && (RdW != zero) && (RdW == Rs1E)) 
        begin
            ForwardAE = 3'b001;
        end
    end

    // Selects the forwarding source of GPR operand B, with the youngest producer first.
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

    // Selects the forwarding source of FPR operand A, where f0 is a real register.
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

    // Selects the forwarding source of FPR operand B.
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
        
    // Selects the forwarding source of FPR operand C (rs3).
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

    // Generates the stall of every stage and the M-stage flush.
    always_comb
    begin
        StallF = MemStall || FPUStall || WfiStallE || LWStall || ITLBWaitF;
        StallD = MemStall || FPUStall || WfiStallE || LWStall || ITLBWaitF;
        StallE = MemStall || FPUStall || WfiStallE;
        StallM = MemStall;
        StallW = MemStall;
        FlushM = TrapIsSet || SerializeM || ((FPUStall || WfiStallE) && !MemStall);
    end

    // Generates the W, D and E stage flushes from trap, redirect, serialisation, FENCE.I and load-use events.
    always_comb
    begin
        FlushW = TrapTakenM;
        FlushD = PCSrcE || TrapIsSet || SerializeM || FenceIFlush;
        FlushE = FlushD || ((LWStall || ITLBWaitF) && !StallE);
    end
endmodule
