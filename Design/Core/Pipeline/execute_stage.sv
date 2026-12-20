import shared_pkg::*;
import pipe_pkg::*;

// Instantiated in riscv_processor as Execute and in execute_top as DUT.
module execute_stage
#(
    parameter int DATA_WIDTH = 32,
    parameter int STAGES = 4,
    parameter int PMP_COUNT = 16,
    parameter int PMPADDR_W = 32,
    parameter int ASID_W    = 9,
    parameter int PPN_W     = 22,
    parameter int VPN_W     = 20
)
(
    input clk,
    input rst,

    input idex_t IdExE,
    input DataExcM,
    input exc_cause_t DataExcCauseM,
    input [DATA_WIDTH-1:0] DataTvalM,

    input [2:0] ForwardAE,
    input [2:0] ForwardBE,
    input signed [DATA_WIDTH-1:0] ResultW,

    input TimerInterrupt,
    input ExternalInterrupt,
    input SoftwareInterrupt,
    input SExternalInterrupt,
    input [63:0] MTime,

    input StallE,
    input StallM,
    input FlushM,

    input logic [63:0] FPUOutW,
    input logic [1:0] ForwardFloatingAE,
    input logic [1:0] ForwardFloatingBE,
    input logic [1:0] ForwardFloatingCE,

    output exmem_t ExMemM,
    output logic FenceIStartE,
    output logic PCSrcE,
    output logic [DATA_WIDTH-1:0] PCTargetE,
    output logic [DATA_WIDTH-1:0] CsrOutM,

    output logic TrapIsSet,
    output logic TrapTakenM,
    output logic TrapPendingM,
    output logic SerializeM,
    output logic [DATA_WIDTH-1:0] CsrOutPC,

    output logic FPUBusyE,
    output logic FPUDoneE,
    output logic DivWaitE,
    output priv_mode_t PrivMode,
    output priv_mode_t DataMode,
    output logic [7:0] PmpCfg [PMP_COUNT],
    output logic [PMPADDR_W-1:0] PmpAddr [PMP_COUNT],
    output logic [PMPADDR_W:0] PmpNapotMask [PMP_COUNT],
    output vm_mode_t SatpMode,
    output logic [ASID_W-1:0] SatpAsid,
    output logic [PPN_W-1:0] SatpPpn,
    output logic MStatusSUM,
    output logic MStatusMXR,
    output logic TLBFlush,
    output logic TLBFlushAnyVA,
    output logic TLBFlushAnyAsid,
    output logic [VPN_W-1:0] TLBFlushVPN,
    output logic [ASID_W-1:0] TLBFlushAsid,
    output logic WfiStallE,
    output logic FsOff,
    output logic [2:0] Frm
);


    localparam int FLP_WIDTH = 64;
    localparam bit IS_RV64 = (DATA_WIDTH == 64);
    localparam bit IS_RV32 = (DATA_WIDTH == 32);
    logic signed [DATA_WIDTH:0] ALUOutE;
    logic signed [DATA_WIDTH-1:0] SrcAE;
    logic signed [DATA_WIDTH-1:0] SrcAALUE;
    logic signed [DATA_WIDTH-1:0] SrcBE;
    logic signed [DATA_WIDTH-1:0] SrcBALUE;
    logic signed [DATA_WIDTH-1:0] WriteDataE;
    logic signed [DATA_WIDTH-1:0] ResultE;
    logic signed [DATA_WIDTH-1:0] ResultM;
    logic branch_true;
    logic TakenE;
    logic AdvanceE;
    logic ExcValidE, ExcValidM;
    exc_cause_t ExcCauseE, ExcCauseM;
    logic [DATA_WIDTH-1:0] ExcTvalE, ExcTvalM;
    logic CsrAccessM, MRetM, SRetM, WfiM, SFenceVmaM;
    csr_t CsrOperationM;
    csr_index_t CsrIndexM;
    gpr_t Rs1M;
    logic [DATA_WIDTH-1:0] CsrInM;
    logic ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, SExternalInterruptM;
    logic IrqPendingM;
    logic [63:0] MTimeM;
    logic [FLP_WIDTH-1:0] FPUInAE,FPUInBE, FPUInAETemp, FPUInCE;
    logic [FLP_WIDTH-1:0] FPUResultE;
    logic [DATA_WIDTH-1:0] FPUIntResultE;
    fflags_t FPUFlagsE;
    logic [FLP_WIDTH-1:0] HeldFPUOutW;
    logic UseHeldFpAE, UseHeldFpBE, UseHeldFpCE;
    logic [DATA_WIDTH-1:0] PCE;
    logic [DATA_WIDTH-1:0] PCM;
    logic [DATA_WIDTH-1:0] AddressE;
    logic DivE;
    logic DivDoneE;
    logic [DATA_WIDTH-1:0] QuotientE, RemainderE;
    round_mode_t DynRoundMode,ActualRoundMode;

    logic [FLP_WIDTH-1:0] FPUInBSelE;
    logic [FLP_WIDTH-1:0] FPUInCSelE;
    logic unused_idex;

    // Reduces the ID/EX members that this stage does not read so that they count as used.
    always_comb
    begin
        unused_idex = ^{IdExE.Rs2E, IdExE.Rs3FE, IdExE.Rs1FE, IdExE.Rs2FE};
    end

    // Selects the held FPU result in place of the forwarded B and C operands of a delayed FP issue.
    always_comb
    begin
        if(UseHeldFpBE)
            FPUInBSelE = HeldFPUOutW;
        else
            FPUInBSelE = FPUInBE;
        if(UseHeldFpCE)
            FPUInCSelE = HeldFPUOutW;
        else
            FPUInCSelE = FPUInCE;
    end

    risc_alu #(.DATA_WIDTH(DATA_WIDTH)) ALU
    (
        .SrcA(SrcAALUE),
        .SrcB(SrcBALUE),
        .alu_branch_control(branch_t'(IdExE.funct3E)),
        .alu_control(IdExE.ALUControlE),
        .Y(ALUOutE),
        .branch_true(branch_true)
    );

    risc_fpu #(.STAGES(STAGES),.DATA_WIDTH(DATA_WIDTH)) FPU
    (
        .clk(clk),
        .rst(rst),
        .valid(IdExE.FPUValidE & IdExE.ValidE & !FPUDoneE & !ExMemM.ValidM),
        .hold(StallE),
        .InA(FPUInAE),
        .InB(FPUInBSelE),
        .InC(FPUInCSelE),
        .IntA(SrcAE),
        .Fmt(IdExE.FmtE),
        .round_mode(ActualRoundMode),
        .operation(IdExE.FPUControlE),
        .busy(FPUBusyE),
        .done(FPUDoneE),
        .Fflags(FPUFlagsE),
        .Result(FPUResultE),
        .IntResult(FPUIntResultE)
    );

    non_restoring_divider #(.WIDTH(DATA_WIDTH)) DIVIDER
    (
        .clk(clk),
        .rst(rst),
        .start(DivE && !ExMemM.ValidM),
        .hold(StallE),
        .done(DivDoneE),
        .sign(IdExE.ALUControlE inside {DIV, REM}),
        .dividend(SrcAALUE),
        .divisor(SrcBALUE),
        .quotient(QuotientE),
        .remainder(RemainderE)
    );


    risc_mux4 #(.DATA_WIDTH(DATA_WIDTH)) M1 
    (
        .IN_1(IdExE.RD1E),
        .IN_2(ResultW),
        .IN_3(ResultM),
        .IN_4('0),
        .IN_5('0),
        .IN_6('0),
        .IN_7('0),
        .IN_8('0),
        .sel(ForwardAE),
        .Y(SrcAE)
    );


    risc_mux4 #(.DATA_WIDTH(DATA_WIDTH)) M2 
    (
        .IN_1(IdExE.RD2E),
        .IN_2(ResultW),
        .IN_3(ResultM),
        .IN_4('0),
        .IN_5('0),
        .IN_6('0),
        .IN_7('0),
        .IN_8('0),
        .sel(ForwardBE),
        .Y(WriteDataE)
    );

    risc_mux2 #(.DATA_WIDTH(DATA_WIDTH)) M3 
    (
        .IN_1(WriteDataE),
        .IN_2(IdExE.SignImmE),
        .sel(IdExE.ALUSrcE),
        .Y(SrcBE)
    );

    risc_mux3 #(.DATA_WIDTH(FLP_WIDTH)) F1
    (
        .IN_1(IdExE.RD1FE),
        .IN_2(FPUOutW),
        .IN_3(ExMemM.FPUOutM),
        .IN_4('0),
        .sel(ForwardFloatingAE),
        .Y(FPUInAETemp)
    );

    risc_mux3 #(.DATA_WIDTH(FLP_WIDTH)) F3
    (
        .IN_1(IdExE.RD3FE),
        .IN_2(FPUOutW),
        .IN_3(ExMemM.FPUOutM),
        .IN_4('0),
        .sel(ForwardFloatingCE),
        .Y(FPUInCE)
    );

    risc_mux3 #(.DATA_WIDTH(FLP_WIDTH)) F2
    (
        .IN_1(IdExE.RD2FE),
        .IN_2(FPUOutW),
        .IN_3(ExMemM.FPUOutM),
        .IN_4('0),
        .sel(ForwardFloatingBE),
        .Y(FPUInBE)
    );


    exc_cause_t CsrExcCauseM;
    logic [DATA_WIDTH-1:0] CsrAddressM;

    // Selects the exception cause and trap value passed to the CSR file from the M-stage exception or the data access exception.
    always_comb
    begin
        if(ExcValidM)
        begin
            CsrExcCauseM = ExcCauseM;
            CsrAddressM = ExcTvalM;
        end
        else
        begin
            CsrExcCauseM = DataExcCauseM;
            CsrAddressM = DataTvalM;
        end
    end

    csr_file #(.DATA_WIDTH(DATA_WIDTH),.PMP_COUNT(PMP_COUNT),.PMPADDR_W(PMPADDR_W),.ASID_W(ASID_W),.PPN_W(PPN_W)) CSR 
    (
        .clk(clk),
        .rst(rst),
        .CsrOperation(CsrOperationM),
        .Rs(Rs1M),
        .ExcValid(ExcValidM || DataExcM),
        .ExcCause(CsrExcCauseM),
        .mret(MRetM),
        .sret(SRetM),
        .Wfi(WfiM),
        .SfenceVma(SFenceVmaM),
        .SfenceAsid(TLBFlushAsid),
        .FpRegWrite(ExMemM.FPURegWriteM),
        .FpFlags(ExMemM.FpFlagsM),
        .MTime(MTimeM),
        .PC(PCM),
        .Address(CsrAddressM),
        .CsrAccess(CsrAccessM),
        .Commit(ExMemM.ValidM && !StallM),
        .ExternalInterrupt(ExternalInterruptM),
        .TimerInterrupt(TimerInterruptM),
        .SoftwareInterrupt(SoftwareInterruptM),
        .SExternalInterrupt(SExternalInterruptM),
        .CsrIn(CsrInM),
        .CsrIndex(CsrIndexM),
        .CsrOutPC(CsrOutPC),
        .CsrOut(CsrOutM),
        .TrapIsSet(TrapIsSet),
        .TrapTaken(TrapTakenM),
        .InterruptPending(IrqPendingM),
        .RoundingMode(DynRoundMode),
        .PrivMode(PrivMode),
        .DataMode(DataMode),
        .PmpCfg(PmpCfg),
        .PmpAddr(PmpAddr),
        .PmpNapotMask(PmpNapotMask),
        .SatpMode(SatpMode),
        .SatpAsid(SatpAsid),
        .SatpPpn(SatpPpn),
        .MStatusSUM(MStatusSUM),
        .MStatusMXR(MStatusMXR),
        .TLBFlush(TLBFlush),
        .TLBFlushAnyVA(TLBFlushAnyVA),
        .TLBFlushAnyAsid(TLBFlushAnyAsid),
        .WfiStall(WfiStallE),
        .FsOff(FsOff)
    );

    // Derives the trap-pending flag, the TLB flush operands and the CSR serialisation condition of the M-stage instruction.
    always_comb
    begin
        TrapPendingM = ExcValidM || IrqPendingM;
        TLBFlushVPN  = CsrInM[VPN_W+11:12];
        TLBFlushAsid = ExMemM.WriteDataM[ASID_W-1:0];
        SerializeM = ExMemM.ValidM && !StallM && !TrapIsSet && (CsrAccessM || WfiM || SFenceVmaM);
    end

    // Samples the interrupt lines and MTime before any D-cache request, and bubbles also sample the lines to wake WFI.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            {ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, SExternalInterruptM} <= '0;
            MTimeM <= '0;
        end
        else if (!StallM)
        begin
            {ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, SExternalInterruptM} <=
                {ExternalInterrupt, TimerInterrupt, SoftwareInterrupt, SExternalInterrupt};
            MTimeM <= MTime;
        end
    end

    // Holds the write-back FPU result so that a delayed FP issue still gets a forwarded operand after its producer leaves WB.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            UseHeldFpAE <= 1'b0;
            UseHeldFpBE <= 1'b0;
            UseHeldFpCE <= 1'b0;
            HeldFPUOutW <= '0;
        end
        else
        begin
            UseHeldFpAE <= 1'b0;
            UseHeldFpBE <= 1'b0;
            UseHeldFpCE <= 1'b0;
            if (ExMemM.ValidM && !StallM && IdExE.ValidE && IdExE.FPUValidE && !FPUDoneE && !TrapIsSet && !SerializeM)
            begin
                UseHeldFpAE <= (ForwardFloatingAE == 2'b01);
                UseHeldFpBE <= (ForwardFloatingBE == 2'b01);
                UseHeldFpCE <= (ForwardFloatingCE == 2'b01);
                HeldFPUOutW <= FPUOutW;
            end
        end
    end

    // Registers the EX/MEM pipeline controls, results and exception information.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ExMemM <= EXMEM_RESET;
            ExcValidM <= 0;
            ExcCauseM <= InstrAddrMisaligned;
            ExcTvalM <= '0;
            CsrAccessM <= 0;
            CsrOperationM <= system;
            CsrIndexM <= csr_index_t'(0);
            CsrInM <= '0;
            Rs1M <= zero;
            MRetM <= 0;
            SRetM <= 0;
            WfiM <= 0;
            SFenceVmaM <= 0;
        end
        else if (FlushM)
        begin
            ExMemM <= EXMEM_RESET;
            ExcValidM <= 0;
            ExcCauseM <= InstrAddrMisaligned;
            ExcTvalM <= '0;
            CsrAccessM <= 0;
            CsrOperationM <= system;
            CsrIndexM <= csr_index_t'(0);
            CsrInM <= '0;
            Rs1M <= zero;
            MRetM <= 0;
            SRetM <= 0;
            WfiM <= 0;
            SFenceVmaM <= 0;
        end
        else if (!StallM)
        begin
            ExMemM.ValidM <= IdExE.ValidE;
            ExMemM.FenceIM <= FenceIStartE;
            ExMemM.RegWriteM <= IdExE.RegWriteE;
            ExMemM.SelectorM <= IdExE.SelectorE;
            ExMemM.MemWriteM <= IdExE.MemWriteE;
            ExMemM.MemReadM <= IdExE.MemReadE;
            ExMemM.AmoM <= IdExE.AmoE;
            ExMemM.AmoOpM <= IdExE.AmoOpE;
            ExMemM.ALUOutM <= ResultE;
            if(IdExE.FpStoreE)
                ExMemM.WriteDataM <= DATA_WIDTH'(FPUInBE);
            else
                ExMemM.WriteDataM <= WriteDataE;
            ExMemM.RdM <= IdExE.RdE;
            ExMemM.funct3M <= IdExE.funct3E;
            ExMemM.PCPlus4M <= IdExE.PCPlus4E;
            ExMemM.IsCompressedM <= IdExE.IsCompressedE;
            ExcValidM <= ExcValidE;
            ExcCauseM <= ExcCauseE;
            ExcTvalM <= ExcTvalE;
            CsrAccessM <= IdExE.CsrAccessE;
            CsrOperationM <= IdExE.CsrOperationE;
            CsrIndexM <= IdExE.CsrIndexE;
            CsrInM <= SrcAE;
            Rs1M <= IdExE.Rs1E;
            MRetM <= IdExE.MRetE;
            SRetM <= IdExE.SRetE;
            WfiM <= IdExE.WfiE;
            SFenceVmaM <= IdExE.SFenceVmaE;
            ExMemM.FpLoadM <= IdExE.FpLoadE;
            ExMemM.FpStoreDataM <= FPUInBE;
            ExMemM.FpFlagsM <= '0;
            if(IdExE.FPUValidE)
                ExMemM.FpFlagsM <= FPUFlagsE;
            ExMemM.RdFM <= IdExE.RdFE;
            ExMemM.FPUOutM <= FPUResultE;
            ExMemM.FPURegWriteM <= IdExE.FPURegWriteE;
            ExMemM.MoveOperationM <= IdExE.MoveOperationE;
        end
    end

    logic [4:0] Shamt;

    // Takes the shift amount from the low bits of the second operand.
    always_comb
    begin
        Shamt = SrcBE[4:0];
    end

    // Selects the ALU operands: PC for AUIPC, and sign or zero extension of the low word for RV64 word operations.
    always_comb
    begin
        if(IdExE.AuipcE)
            SrcAALUE = signed'(PCE);
        else
            SrcAALUE = SrcAE;
        SrcBALUE = SrcBE;
        if(IS_RV64 && IdExE.WordOpE)
        begin
            if(IdExE.ALUControlE inside {SRL, DIVU, REMU})
                SrcAALUE = signed'(DATA_WIDTH'(SrcAE[31:0]));
            else
                SrcAALUE = DATA_WIDTH'(signed'(SrcAE[31:0]));
            if(IdExE.ALUControlE inside {DIVU, REMU})
                SrcBALUE = signed'(DATA_WIDTH'(SrcBE[31:0]));
            else if(IdExE.ALUControlE inside {SLL, SRL, SRA})
                SrcBALUE = DATA_WIDTH'(Shamt);
            else
                SrcBALUE = DATA_WIDTH'(signed'(SrcBE[31:0]));
        end
    end

    // Selects the E-stage result between the ALU output and the divider quotient or remainder, and derives the divider wait.
    always_comb
    begin
        DivE = IdExE.ValidE && (IdExE.ALUControlE inside {DIV, DIVU, REM, REMU});
        DivWaitE = DivE && !DivDoneE;
        ResultE = ALUOutE[DATA_WIDTH-1:0];
        if(IdExE.ALUControlE inside {DIV, DIVU})
            ResultE = QuotientE;
        else if(IdExE.ALUControlE inside {REM, REMU})
            ResultE = RemainderE;
        if(IS_RV64 && IdExE.WordOpE)
            ResultE = DATA_WIDTH'(signed'(ResultE[31:0]));
        if(IdExE.MoveOperationE == FPUToReg)
            ResultE = FPUIntResultE;
        AddressE = ALUOutE[DATA_WIDTH-1:0];
    end

    // Selects the value that the instruction in M writes back, which is also the forwarding source.
    always_comb
    begin
        // Selects PC plus 4, the CSR value or the ALU output as the M-stage result.
        case(ExMemM.SelectorM)
            PCToReg:  ResultM = ExMemM.PCPlus4M;
            CSRToReg: ResultM = CsrOutM;
            default:  ResultM = ExMemM.ALUOutM;
        endcase
    end

    // Derives the instruction PCs, the branch or jump target, the taken flag and the FENCE.I start.
    always_comb
    begin
        if (IdExE.IsCompressedE)
        begin
            PCE = IdExE.PCPlus4E - DATA_WIDTH'(2);
        end
        else
        begin
            PCE = IdExE.PCPlus4E - DATA_WIDTH'(4);
        end
        if (ExMemM.IsCompressedM)
        begin
            PCM = ExMemM.PCPlus4M - DATA_WIDTH'(2);
        end
        else
        begin
            PCM = ExMemM.PCPlus4M - DATA_WIDTH'(4);
        end
        if(IdExE.JalrE)
            PCTargetE = {AddressE[DATA_WIDTH-1:1], 1'b0};
        else
            PCTargetE = IdExE.PCBranchE;
        TakenE = (IdExE.BranchE & branch_true) | IdExE.JumpE;
        AdvanceE = IdExE.ValidE && !StallE;
        PCSrcE = AdvanceE && TakenE && !ExcValidE;
        FenceIStartE = AdvanceE && IdExE.FenceIE && !TrapIsSet && !SerializeM;
    end


    // Detects the synchronous exception of the EX instruction and sets its cause and trap value.
    always_comb
    begin
        ExcValidE = 1'b1;
        ExcCauseE = InstrAddrMisaligned;
        ExcTvalE = '0;
        if(IdExE.FetchExcE)
        begin
            ExcCauseE = IdExE.FetchExcCauseE;
            if(IdExE.FetchExcHiE)
                ExcTvalE = PCE + DATA_WIDTH'(2);
            else
                ExcTvalE = PCE;
        end
        else if(IdExE.IllegaleInstructionE)
            ExcCauseE = IllegalInstr;
        else if(IdExE.EbreakE)
            ExcCauseE = Breakpoint;
        else if(IdExE.EcallE)
        begin
            // Selects the ECALL cause from the current privilege mode.
            case(PrivMode)
                UserMode:       ExcCauseE = EcallU;
                SupervisorMode: ExcCauseE = EcallS;
                default:        ExcCauseE = EcallM;
            endcase
        end
        else if(IdExE.AmoE)
        begin
            if(IdExE.MemWriteE)
                ExcCauseE = StoreAccessFault;
            else
                ExcCauseE = LoadAccessFault;
            ExcTvalE = AddressE;
            // Detects a misaligned AMO address from the access size.
            case(load_store_t'(IdExE.funct3E))
                W:       ExcValidE = |AddressE[1:0];
                D:       ExcValidE = |AddressE[2:0];
                default: ExcValidE = 1'b0;
            endcase
        end
        else if(IS_RV32 && (IdExE.FpLoadE || IdExE.FpStoreE) && (load_store_t'(IdExE.funct3E) == D))
        begin
            if(IdExE.FpStoreE)
                ExcCauseE = StoreAddrMisaligned;
            else
                ExcCauseE = LoadAddrMisaligned;
            ExcTvalE = AddressE;
            ExcValidE = |AddressE[1:0];
        end
        else
            ExcValidE = 1'b0;
    end

    // Selects the held FPU result in place of the forwarded A operand of a delayed FP issue.
    always_comb
    begin
        if(UseHeldFpAE)
            FPUInAE = HeldFPUOutW;
        else
            FPUInAE = FPUInAETemp;
    end

    // Derives the effective rounding mode, resolving the dynamic mode from frm.
    always_comb
    begin
        Frm = 3'(DynRoundMode);
        ActualRoundMode = IdExE.RoundModeE;
        if(IdExE.RoundModeE == DYN)
        begin
            ActualRoundMode = DynRoundMode;
        end
    end
endmodule
