// =============================================================================
// csr_file.sv
// -----------------------------------------------------------------------------
// Control and Status Register (CSR) file for RISC-V processor (M, S and U mode).
//
// Responsibilities:
//   - Hold the machine and supervisor CSRs as explicit registers (no CSR array);
//     sstatus, sie and sip are views of the machine state
//   - Read any implemented CSR combinationally; flag unknown CSRs as illegal
//   - Route traps to M or S (medeleg/mideleg) and pick the interrupt to take
//   - Take traps (exceptions and interrupts), MRET and SRET in the same cycle the
//     instruction is in M, so the trapping instruction never retires
//   - Process CSR read/write operations (CSRRW, CSRRS, CSRRC, etc.)
//   - Hold the privilege mode; check CSR privilege, mcounteren, MRET and WFI
//   - Count cycles and retired instructions (64-bit on RV32 and RV64)
//   - Hold satp (RV32 Sv32; RV64 Sv39/Sv48/Sv57, ASID on both) and SUM/MXR/TVM;
//     request a TLB flush on a committed SFENCE.VMA (by address and/or ASID)
//     or on a satp write that changes MODE
//   - Read time/timeh from the MTime input
//   - Sstc: stimecmp(h), menvcfg.STCE; mip.STIP = (MTime >= stimecmp) while STCE = 1
//   - Hold the instruction after a WFI in EX until an interrupt is pending
//   - Provide rounding mode for FPU operations
//
// Every state update happens only on Commit (a valid M instruction that
// advances this cycle), so a stalled pipeline never repeats a side effect.
// The one exception is WfiWait, which clears when an interrupt is pending.
// =============================================================================
import shared_pkg::*;
`include "csr_defs.sv"

module csr_file
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input clk,
    input rst,

    // ─── CSR operation interface ─────────────────────────────────────────────
    input csr_t CsrOperation,             // CSR operation type
    input gpr_t Rs,                       // rs1 index (uimm for the immediate forms)
    input ExcValid,                       // Synchronous exception of the M instruction
    input exc_cause_t ExcCause,           // Binary exception code
    input mret,                           // MRET instruction flag
    input sret,                           // SRET instruction flag
    input [DATA_WIDTH-1:0] PC,            // PC of the M instruction (for mepc)
    input [DATA_WIDTH-1:0] Address,       // Trap value for the exception (for mtval)
    input CsrAccess,                      // CSR access enable
    input [DATA_WIDTH-1:0] CsrIn,         // CSR write data (forwarded rs1)
    input Commit,                         // Valid M instruction that advances this cycle
    input Wfi,                            // WFI instruction flag
    input SfenceVma,                      // SFENCE.VMA instruction flag
    input [MMU_ASID_W-1:0] SfenceAsid,    // SFENCE.VMA rs2 value (ASID); rs1 value is CsrIn
    input FpOp,                           // Valid FP instruction in M (needs mstatus.FS != Off)
    input FpRegWrite,                     // That FP instruction writes an FPR (sets FS = Dirty)
    input [63:0] MTime,                   // Machine timer (time/timeh)

    // ─── Interrupt inputs ─────────────────────────────────────────────────────
    input TimerInterrupt,                 // Timer interrupt
    input ExternalInterrupt,              // External hardware interrupt
    input SoftwareInterrupt,              // Software interrupt
    input SExternalInterrupt,             // Supervisor external interrupt line (PLIC context 1)

    // ─── CSR register index ───────────────────────────────────────────────────
    input csr_index_t CsrIndex,           // CSR address

    // ─── Outputs ───────────────────────────────────────────────────────────────
    output logic [DATA_WIDTH-1:0] CsrOutPC,   // Redirect target: trap vector, mepc or sepc
    output logic [DATA_WIDTH-1:0] CsrOut,     // CSR read data
    output logic TrapIsSet,                   // Redirect now: trap taken, MRET or SRET
    output logic TrapTaken,                   // Exception or interrupt taken: squash MEM/WB
    output logic InterruptPending,            // Enabled interrupt waiting
    output round_mode_t RoundingMode,         // FPU rounding mode
    output priv_mode_t PrivMode,              // Current privilege mode
    output priv_mode_t DataMode,
    output logic [7:0] PmpCfg [PMP_ENTRIES],
    output logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES],
    output vm_mode_t SatpMode,                // satp.MODE
    output logic [MMU_ASID_W-1:0] SatpAsid,   // satp.ASID
    output logic [MMU_PPN_W-1:0] SatpPpn,     // satp.PPN: root page table
    output logic MStatusSUM,                  // mstatus.SUM
    output logic MStatusMXR,                  // mstatus.MXR
    output logic TLBFlush,                    // SFENCE.VMA, or satp write changing MODE, commits
    output logic TLBFlushAnyVA,               // ... for every address (rs1 value 0, or MODE change)
    output logic TLBFlushAnyAsid,             // ... for every ASID, global pages too (rs2 value 0, or MODE change)
    output logic WfiStall                     // Hold EX: after WFI, no interrupt pending
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);
    localparam logic [1:0] MXL = IS_RV64 ? 2'd2 : 2'd1;
    localparam logic [DATA_WIDTH-1:0] MISA_VALUE = {MXL, {(DATA_WIDTH-2){1'b0}}}
                                                 | (DATA_WIDTH'(1) << `MISA_A)
                                                 | (DATA_WIDTH'(1) << `MISA_I)
                                                 | (DATA_WIDTH'(1) << `MISA_M)
                                                 | (DATA_WIDTH'(1) << `MISA_F)
                                                 | (DATA_WIDTH'(1) << `MISA_S)
                                                 | (DATA_WIDTH'(1) << `MISA_U);
    localparam logic [DATA_WIDTH-1:0] MVENDORID_VALUE = DATA_WIDTH'(32'h48_41_4E_4F);
    localparam logic [63:0] MSTATUS_UXL64 = 64'd2 << `UXLS;     // UXL = 64-bit (zero at RV32)
    localparam logic [63:0] MSTATUS_SXL64 = 64'd2 << `SXLS;     // SXL = 64-bit (zero at RV32)
    // sstatus = mstatus & mask: SIE, SPIE, SPP, FS, SUM, MXR, SD (+ UXL on RV64)
    localparam logic [DATA_WIDTH-1:0] SSTATUS_MASK = DATA_WIDTH'(IS_RV64 ? 64'h8000_0002_000C_6122
                                                                        : 64'h0000_0000_800C_6122);
    // bits 0-9 and 19, + page faults 12, 13, 15 (Spike csrs.cc:1176 mmu_exceptions)
    localparam logic [19:0] MEDELEG_MASK = 20'h8_B3FF;

    // ─── Architectural state ──────────────────────────────────────────────────
    logic                  MStatusMIE;      // mstatus.MIE
    logic                  MStatusMPIE;     // mstatus.MPIE
    priv_mode_t            MStatusMPP;      // mstatus.MPP (U, S or M)
    logic                  MStatusSIE;      // mstatus.SIE
    logic                  MStatusSPIE;     // mstatus.SPIE
    logic                  MStatusSPP;      // mstatus.SPP (1 = S, 0 = U)
    logic                  MStatusTSR;      // mstatus.TSR
    logic                  MStatusMPRV;     // mstatus.MPRV
    logic                  MStatusTW;       // mstatus.TW
    logic                  MStatusTVM;      // mstatus.TVM
    logic                  MenvcfgFIOM;     // menvcfg.FIOM (no effect)
    logic                  MenvcfgStce;     // menvcfg.STCE (Sstc enable)
    logic [63:0]           Stimecmp;        // stimecmp (+ stimecmph on RV32)
    logic                  SenvcfgFIOM;     // senvcfg.FIOM (no effect)
    logic [1:0]            MStatusFS;       // mstatus.FS (0 Off, 1 Initial, 2 Clean, 3 Dirty)
    logic [2:0]            Mcounteren;      // mcounteren.{IR, TM, CY}
    logic [2:0]            Scounteren;      // scounteren.{IR, TM, CY}
    logic [19:0]           Medeleg;         // medeleg (bits of MEDELEG_MASK)
    logic [2:0]            Mideleg;         // mideleg.{SEI, STI, SSI}
    logic                  WfiWait;         // WFI retired, waiting for an interrupt
    logic                  MieMEIE;         // mie.MEIE
    logic                  MieMTIE;         // mie.MTIE
    logic                  MieMSIE;         // mie.MSIE
    logic                  MieSEIE;         // mie.SEIE
    logic                  MieSTIE;         // mie.STIE
    logic                  MieSSIE;         // mie.SSIE
    logic                  MipSeipSw;       // mip.SEIP software bit
    logic                  MipStip;         // mip.STIP
    logic                  MipSsip;         // mip.SSIP
    logic                  StimecmpHit;     // MTime >= stimecmp, unsigned
    logic [DATA_WIDTH-1:0] Mtvec;           // mtvec (bit 1 always 0)
    logic [DATA_WIDTH-1:0] Mscratch;        // mscratch
    logic [DATA_WIDTH-1:0] Mepc;            // mepc (bits 1:0 always 0)
    logic [DATA_WIDTH-1:0] Mcause;          // mcause
    logic [DATA_WIDTH-1:0] Mtval;           // mtval
    logic [DATA_WIDTH-1:0] Stvec;           // stvec (bit 1 always 0)
    logic [DATA_WIDTH-1:0] Sscratch;        // sscratch
    logic [DATA_WIDTH-1:0] Sepc;            // sepc (bits 1:0 always 0)
    logic [DATA_WIDTH-1:0] Scause;          // scause
    logic [DATA_WIDTH-1:0] Stval;           // stval
    logic [63:0]           Mcycle;          // mcycle (+ mcycleh on RV32)
    logic [63:0]           Minstret;        // minstret (+ minstreth on RV32)
    logic [4:0]            Fflags;          // fflags
    logic [2:0]            Frm;             // frm

    // ─── Internal wires ───────────────────────────────────────────────────────
    logic [DATA_WIDTH-1:0] MStatusValue;    // mstatus as read
    logic [DATA_WIDTH-1:0] MieValue;        // mie as read
    logic [DATA_WIDTH-1:0] MipValue;        // mip as read
    logic [DATA_WIDTH-1:0] SstatusValue;    // sstatus as read
    logic [DATA_WIDTH-1:0] MidelegMask;     // mideleg spread to the mip/mie bit positions
    logic [DATA_WIDTH-1:0] CsrBase;         // CSR value that csrrs/csrrc modify
    logic                  CsrExists;       // CsrIndex names an implemented CSR
    logic                  CounterGated;    // Counter read blocked by mcounteren/scounteren
    logic                  PrivIllegal;     // Illegal in the current privilege mode
    logic                  CsrIllegal;      // Unknown CSR or privilege violation
    logic                  WfiWake;         // Interrupt pending locally (mip & mie)
    logic                  CsrWrite;        // This CSR instruction writes its CSR
    logic [DATA_WIDTH-1:0] CsrWriteData;    // Value written by the CSR instruction
    vm_mode_t              SatpWrMode;      // satp fields of CsrWriteData (Priv §12.1.11)
    logic [MMU_ASID_W-1:0] SatpWrAsid;
    logic [MMU_PPN_W-1:0]  SatpWrPpn;
    logic                  SatpWrModeOk;    // MODE is implemented; otherwise the write changes nothing
    logic [DATA_WIDTH-1:0] SatpValue;       // satp read value
    logic [DATA_WIDTH-1:0] Uimm;            // Zero-extended immediate operand
    logic                  ExceptionValid;  // Synchronous exception of the M instruction
    logic [DATA_WIDTH-1:0] ExceptionCause;  // mcause code of the exception
    logic [DATA_WIDTH-1:0] IrqPendM;        // Enabled pending interrupts routed to M
    logic [DATA_WIDTH-1:0] IrqPendS;        // Enabled pending interrupts delegated to S
    logic [DATA_WIDTH-1:0] IrqSel;          // Interrupts of the group taken first
    logic                  IrqToS;          // The interrupt is delegated to S
    logic [DATA_WIDTH-1:0] InterruptCause;  // mcause code of the interrupt
    logic                  ToS;             // The trap is taken in S-mode
    logic                  MretTaken;       // MRET commits this cycle
    logic                  SretTaken;       // SRET commits this cycle
    logic                  Retire;          // Instruction retires (minstret)
    logic                  CounterWrite;    // This cycle's CSR instruction writes its CSR
    logic                  SatpModeChange;  // This cycle's CSR instruction writes a new satp.MODE
    logic [7:0]            PmpCfgWrByte [DATA_WIDTH/8];     // legal pmpcfg byte k of CsrWriteData
    logic [3:0]            PmpAddrIdx;      // pmpaddr entry the CSR instruction addresses
    logic                  PmpAddrNextTorLock;  // the next entry is a locked TOR: this pmpaddr is locked too

    // Each config CSR number advances four entries, including on RV64.
    logic [5:0] PmpCfgFirst;
    assign PmpCfgFirst = {CsrIndex[3:0], 2'b00};
    assign DataMode = MStatusMPRV ? MStatusMPP : PrivMode;

    // ─── Read views ───────────────────────────────────────────────────────────
    always_comb
    begin
        MStatusValue = '0;
        MStatusValue[`MIE] = MStatusMIE;
        MStatusValue[`MPIE] = MStatusMPIE;
        MStatusValue[`MPPE:`MPPS] = MStatusMPP;
        MStatusValue[`FSE:`FSS] = MStatusFS;
        MStatusValue[`MPRV] = MStatusMPRV;
        MStatusValue[`TW] = MStatusTW;
        MStatusValue[`SIE] = MStatusSIE;
        MStatusValue[`SPIE] = MStatusSPIE;
        MStatusValue[`SPP] = MStatusSPP;
        MStatusValue[`TSR] = MStatusTSR;
        MStatusValue[`SUM] = MStatusSUM;
        MStatusValue[`MXR] = MStatusMXR;
        MStatusValue[`TVM] = MStatusTVM;
        MStatusValue = MStatusValue | MSTATUS_UXL64[DATA_WIDTH-1:0] | MSTATUS_SXL64[DATA_WIDTH-1:0];
        MStatusValue[DATA_WIDTH-1] = (MStatusFS == 2'b11);   // SD = (FS == Dirty)
        SstatusValue = MStatusValue & SSTATUS_MASK;

        MidelegMask = '0;
        MidelegMask[`SE_I] = Mideleg[2];
        MidelegMask[`ST_I] = Mideleg[1];
        MidelegMask[`SS_I] = Mideleg[0];

        MieValue = '0;
        MieValue[`ME_I] = MieMEIE;
        MieValue[`MT_I] = MieMTIE;
        MieValue[`MS_I] = MieMSIE;
        MieValue[`SE_I] = MieSEIE;
        MieValue[`ST_I] = MieSTIE;
        MieValue[`SS_I] = MieSSIE;

        MipValue = '0;                              // M bits follow the lines; S bits are software
        MipValue[`ME_I] = ExternalInterrupt;
        MipValue[`MT_I] = TimerInterrupt;
        MipValue[`MS_I] = SoftwareInterrupt;
        MipValue[`SE_I] = MipSeipSw | SExternalInterrupt;
        StimecmpHit = (MTime >= Stimecmp);
        MipValue[`ST_I] = MenvcfgStce ? StimecmpHit : MipStip;
        MipValue[`SS_I] = MipSsip;
    end

    // ─── CSR read mux ─────────────────────────────────────────────────────────
    // ─── pmpcfg / pmpaddr write data (Priv §3.7.1) ────────────────────────────
    always_comb
    begin
        PmpAddrIdx = CsrIndex[3:0];
        PmpAddrNextTorLock = (PmpAddrIdx != 4'(PMP_ENTRIES-1)) &&
                             PmpCfg[PmpAddrIdx + 4'd1][`PMP_L] &&
                             (pmp_address_matching_mode_t'(PmpCfg[PmpAddrIdx + 4'd1][`PMP_AE:`PMP_AS]) == TOR);
        for (int k = 0; k < DATA_WIDTH/8; k++)
        begin
            logic CfgLock, CfgExec, CfgWrite, CfgRead;
            logic [1:0] CfgMatch;
            CfgLock  = CsrWriteData[8*k + `PMP_L];
            CfgMatch = CsrWriteData[8*k + `PMP_AS +: 2];
            CfgExec  = CsrWriteData[8*k + `PMP_X];
            CfgWrite = CsrWriteData[8*k + `PMP_W];
            CfgRead  = CsrWriteData[8*k + `PMP_R];
            // R=0 with W=1 is reserved (Priv §3.7.1): WARL, W is kept only with R
            PmpCfgWrByte[k] = {CfgLock, 2'b00, CfgMatch, CfgExec, CfgWrite && CfgRead, CfgRead};
        end
    end

    // ─── satp layout (Priv §12.1.11): split the written value into its fields ─
    generate
        if (IS_RV64)
        begin:gen_satp64
            always_comb
            begin
                SatpWrMode   = vm_mode_t'(CsrWriteData[63:60]);
                SatpWrAsid   = CsrWriteData[59:44];
                SatpWrPpn    = CsrWriteData[43:0];
                SatpWrModeOk = SatpWrMode inside {Bare, Sv39, Sv48, Sv57};
                SatpValue    = {SatpMode, SatpAsid, SatpPpn};
            end
        end:gen_satp64
        else
        begin:gen_satp32
            always_comb
            begin
                SatpWrMode   = CsrWriteData[31] ? Sv32 : Bare;
                SatpWrAsid   = CsrWriteData[30:22];
                SatpWrPpn    = CsrWriteData[21:0];
                SatpWrModeOk = 1'b1;                    // both values of the 1-bit MODE exist
                SatpValue    = {SatpMode == Sv32, SatpAsid, SatpPpn};
            end
        end:gen_satp32
    endgenerate

    always_comb
    begin
        CsrOut = '0;
        CsrExists = 1'b1;
        case(CsrIndex)
            fflags:     CsrOut = DATA_WIDTH'(Fflags);
            frm:        CsrOut = DATA_WIDTH'(Frm);
            fcsr:       CsrOut = DATA_WIDTH'({Frm, Fflags});
            mstatus:    CsrOut = MStatusValue;
            misa:       CsrOut = MISA_VALUE;
            sstatus:    CsrOut = SstatusValue;
            sie:        CsrOut = MieValue & MidelegMask;
            sip:        CsrOut = MipValue & MidelegMask;
            stvec:      CsrOut = Stvec;
            scounteren: CsrOut = DATA_WIDTH'(Scounteren);
            senvcfg:    CsrOut = DATA_WIDTH'(SenvcfgFIOM);
            satp:       CsrOut = SatpValue;
            sscratch:   CsrOut = Sscratch;
            sepc:       CsrOut = Sepc;
            scause:     CsrOut = Scause;
            stval:      CsrOut = Stval;
            medeleg:    CsrOut = DATA_WIDTH'(Medeleg);
            medelegh:   CsrExists = !IS_RV64;       // RV32 only, reads zero
            mideleg:    CsrOut = MidelegMask;
            mie:        CsrOut = MieValue;
            mtvec:      CsrOut = Mtvec;
            mcounteren: CsrOut = DATA_WIDTH'(Mcounteren);
            menvcfg:    begin
                            CsrOut = DATA_WIDTH'(MenvcfgFIOM);
                            if(IS_RV64)
                                CsrOut[DATA_WIDTH-1] = MenvcfgStce;         // menvcfg[63]
                        end
            menvcfgh:   begin
                            CsrOut[DATA_WIDTH-1] = MenvcfgStce;             // menvcfgh[31]
                            CsrExists = !IS_RV64;
                        end
            stimecmp:   CsrOut = Stimecmp[DATA_WIDTH-1:0];
            stimecmph:  begin
                            CsrOut = DATA_WIDTH'(Stimecmp[63:32]);
                            CsrExists = !IS_RV64;
                        end
            mscratch:   CsrOut = Mscratch;
            mepc:       CsrOut = Mepc;
            mcause:     CsrOut = Mcause;
            mtval:      CsrOut = Mtval;
            mip:        CsrOut = MipValue;
            mcycle,
            cycle:      CsrOut = Mcycle[DATA_WIDTH-1:0];
            minstret,
            instret:    CsrOut = Minstret[DATA_WIDTH-1:0];
            time_csr:   CsrOut = MTime[DATA_WIDTH-1:0];
            timeh_csr:  begin
                            CsrOut = DATA_WIDTH'(MTime[63:32]);
                            CsrExists = !IS_RV64;
                        end
            mvendorid:  CsrOut = MVENDORID_VALUE;
            marchid,
            mimpid,
            mhartid:    CsrOut = '0;
            mstatush:   CsrExists = !IS_RV64;       // RV32 only, reads zero
            mcycleh,
            cycleh:     begin
                            CsrOut = DATA_WIDTH'(Mcycle[63:32]);
                            CsrExists = !IS_RV64;
                        end
            minstreth,
            instreth:   begin
                            CsrOut = DATA_WIDTH'(Minstret[63:32]);
                            CsrExists = !IS_RV64;
                        end
            default:    begin
                            if (CsrIndex inside {[pmpcfg0:12'h3AF]}) // (CsrIndex >= 12'h3A0 && CsrIndex <= 12'h3AF)
                            begin
                                CsrExists = !IS_RV64 || !CsrIndex[0];
                                if (CsrExists && int'(PmpCfgFirst) < PMP_ENTRIES)
                                    for (int k = 0; k < DATA_WIDTH/8; k++)
                                        CsrOut[8*k +: 8] = PmpCfg[int'(PmpCfgFirst) + k];
                            end
                            else if (CsrIndex inside {[pmpaddr0:12'h3EF]}) // (CsrIndex >= 12'h3B0 && CsrIndex <= 12'h3EF)
                            begin
                                if (int'(CsrIndex) < int'(pmpaddr0) + PMP_ENTRIES)
                                    CsrOut = DATA_WIDTH'(PmpAddr[CsrIndex[3:0]]);
                            end
                            else
                                // mhpmcounter3-31 (+h on RV32) and mhpmevent3-31 read zero
                                CsrExists = ((CsrIndex >= 12'hB03) && (CsrIndex <= 12'hB1F)) ||
                                            ((CsrIndex >= 12'h323) && (CsrIndex <= 12'h33F)) ||
                                            (!IS_RV64 && (CsrIndex >= 12'hB83) && (CsrIndex <= 12'hB9F));
                        end
        endcase
    end

    // ─── CSR write data ───────────────────────────────────────────────────────
    always_comb
    begin
        Uimm = DATA_WIDTH'(Rs);
        CsrWrite = 1'b0;
        // csrrs/csrrc on mip modify the software SEIP bit, not the OR with the line
        CsrBase = CsrOut;
        if(CsrIndex == mip)
            CsrBase[`SE_I] = MipSeipSw;
        CsrWriteData = CsrOut;
        case(CsrOperation)
            csrrw:  begin
                        CsrWrite = 1'b1;
                        CsrWriteData = CsrIn;
                    end
            csrrs:  begin
                        CsrWrite = (Rs != zero);
                        CsrWriteData = CsrBase | CsrIn;
                    end
            csrrc:  begin
                        CsrWrite = (Rs != zero);
                        CsrWriteData = CsrBase & ~CsrIn;
                    end
            csrrwi: begin
                        CsrWrite = 1'b1;
                        CsrWriteData = Uimm;
                    end
            csrrsi: begin
                        CsrWrite = (Rs != zero);
                        CsrWriteData = CsrBase | Uimm;
                    end
            csrrci: begin
                        CsrWrite = (Rs != zero);
                        CsrWriteData = CsrBase & ~Uimm;
                    end
            default:CsrWrite = 1'b0;
        endcase
    end

    // ─── Trap decision (combinational, same cycle) ───────────────────────────
    always_comb
    begin
        // Privilege-dependent legality (cause 2, mtval 0), folded into CsrIllegal.
        // mcounteren gates S and U, scounteren gates U as well.
        CounterGated = CsrAccess &&
                        (
                        (CsrIndex inside {cycle,cycleh} &&
                            ((PrivMode != MachineMode && !Mcounteren[`CY]) || (PrivMode == UserMode && !Scounteren[`CY]))) ||
                        (CsrIndex inside {time_csr, timeh_csr} &&
                            ((PrivMode != MachineMode && !Mcounteren[`TM]) || (PrivMode == UserMode && !Scounteren[`TM]))) ||
                        (CsrIndex inside {instret,  instreth}  &&
                            ((PrivMode != MachineMode && !Mcounteren[`IR]) || (PrivMode == UserMode && !Scounteren[`IR])))
                        );
        PrivIllegal  = (CsrAccess && (CsrIndex[9:8] > PrivMode)) || 
                        CounterGated ||
                       // Sstc: S needs STCE and mcounteren.TM (Priv §19.1.4, §19.3); U is caught by csr[9:8]
                       (CsrAccess && CsrIndex inside {stimecmp, stimecmph} && PrivMode == SupervisorMode &&
                            (!MenvcfgStce || !Mcounteren[`TM])) ||
                       (mret && (PrivMode != MachineMode)) ||
                       (sret && ((PrivMode == UserMode) || ((PrivMode == SupervisorMode) && MStatusTSR))) ||
                       (Wfi && (PrivMode != MachineMode) && (MStatusTW || PrivMode == UserMode)) ||
                       (FpOp && MStatusFS == 2'b00) ||
                       (CsrAccess && CsrIndex inside {fflags, frm, fcsr} && MStatusFS == 2'b00) ||
                       (SfenceVma && (PrivMode == UserMode || (PrivMode == SupervisorMode && MStatusTVM))) ||
                       (CsrAccess && CsrIndex == satp && PrivMode == SupervisorMode && MStatusTVM);
        CsrIllegal   = (CsrAccess && !CsrExists) || PrivIllegal;
        ExceptionValid = ExcValid || CsrIllegal;
        ExceptionCause = CsrIllegal ? DATA_WIDTH'(IllegalInstr) : DATA_WIDTH'(ExcCause);

        // Interrupt arbitration: M-targeted group first, then the S-delegated group.
        // M interrupts are always on below M, S interrupts never in M.
        IrqPendM = MipValue & MieValue & ~MidelegMask &
                   {DATA_WIDTH{MStatusMIE || (PrivMode != MachineMode)}};
        IrqPendS = MipValue & MieValue & MidelegMask &
                   {DATA_WIDTH{(PrivMode == UserMode) || (PrivMode == SupervisorMode && MStatusSIE)}};
        IrqSel   = (|IrqPendM) ? IrqPendM : IrqPendS;
        IrqToS   = !(|IrqPendM) && (|IrqPendS);
        InterruptPending = |IrqSel;
        // Priority MEI > MSI > MTI > SEI > SSI > STI inside a group
        if(IrqSel[`ME_I])
            InterruptCause = DATA_WIDTH'(`MACHINE_EXTERNAL_INTERRUPT_CAUSE);
        else if(IrqSel[`MS_I])
            InterruptCause = DATA_WIDTH'(`MACHINE_SOFTWARE_INTERRUPT_CAUSE);
        else if(IrqSel[`MT_I])
            InterruptCause = DATA_WIDTH'(`MACHINE_TIMER_INTERRUPT_CAUSE);
        else if(IrqSel[`SE_I])
            InterruptCause = DATA_WIDTH'(`SE_I);
        else if(IrqSel[`SS_I])
            InterruptCause = DATA_WIDTH'(`SS_I);
        else
            InterruptCause = DATA_WIDTH'(`ST_I);

        // Delegation, never from M
        ToS = (PrivMode != MachineMode) &&
              (InterruptPending ? IrqToS : ((ExceptionCause[4:0] < 5'd20) && Medeleg[ExceptionCause[4:0]]));
    end

    // InterruptPending gates the D-cache request before Commit can depend on its hit.
    always_comb
    begin
        TrapTaken = Commit && (InterruptPending || ExceptionValid);
        MretTaken = Commit && mret && !TrapTaken;
        SretTaken = Commit && sret && !TrapTaken;
        TrapIsSet = TrapTaken || MretTaken || SretTaken;
        Retire    = Commit && !TrapTaken;
        CounterWrite = Commit && !TrapTaken && !mret && CsrAccess && CsrWrite;
        // A satp write that keeps MODE needs no flush: entries are ASID-tagged, and
        // ASID reuse needs SFENCE.VMA (Priv §12.2.1). A MODE change flushes everything.
        SatpModeChange  = CsrAccess && CsrWrite && CsrIndex == satp && SatpWrModeOk && SatpWrMode != SatpMode;
        TLBFlush        = Commit && !TrapTaken && (SfenceVma || SatpModeChange);
        // rs1/rs2 value 0 flushes more than rs1/rs2 = x0 asks: always legal (Priv §12.2.1)
        TLBFlushAnyVA   = !SfenceVma || (CsrIn == '0);
        TLBFlushAnyAsid = !SfenceVma || (SfenceAsid == '0);

        // WFI wakes on any locally pending interrupt, ignoring mstatus.MIE and PrivMode
        WfiWake  = |(MipValue & MieValue);
        WfiStall = WfiWait && !WfiWake;

        CsrOutPC = SretTaken ? Sepc : Mepc;
        if(TrapTaken)
        begin
            // Vectored mode adds 4 * cause for interrupts only
            CsrOutPC = ToS ? {Stvec[DATA_WIDTH-1:2], 2'b00} : {Mtvec[DATA_WIDTH-1:2], 2'b00};
            if(InterruptPending && (ToS ? Stvec[`MTVEC_MODE_START] : Mtvec[`MTVEC_MODE_START]))
                CsrOutPC = CsrOutPC + (InterruptCause << 2);
        end
    end

    // ─── State update ─────────────────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst)
    begin:CSR_File
        if (!rst)
        begin:Reset
            MStatusMIE  <= 1'b0;
            MStatusMPIE <= 1'b0;
            MStatusMPP  <= UserMode;
            MStatusSIE  <= 1'b0;
            MStatusSPIE <= 1'b0;
            MStatusSPP  <= 1'b0;
            MStatusTSR  <= 1'b0;
            MStatusMPRV <= 1'b0;
            MStatusTW   <= 1'b0;
            MStatusSUM  <= 1'b0;
            MStatusMXR  <= 1'b0;
            MStatusTVM  <= 1'b0;
            MenvcfgFIOM <= 1'b0;
            MenvcfgStce <= 1'b0;
            Stimecmp    <= '0;
            SenvcfgFIOM <= 1'b0;
            SatpMode    <= Bare;
            SatpAsid    <= '0;
            SatpPpn     <= '0;
            MStatusFS   <= 2'b00;
            Mcounteren  <= '0;
            Scounteren  <= '0;
            Medeleg     <= '0;
            Mideleg     <= '0;
            PrivMode    <= MachineMode;
            for (int i = 0; i < PMP_ENTRIES; i++)
            begin
                PmpCfg[i]  <= (i == 0) ? 8'h1F : '0;
                PmpAddr[i] <= (i == 0) ? '1 : '0;
            end
            WfiWait     <= 1'b0;
            MieMEIE     <= 1'b0;
            MieMTIE     <= 1'b0;
            MieMSIE     <= 1'b0;
            MieSEIE     <= 1'b0;
            MieSTIE     <= 1'b0;
            MieSSIE     <= 1'b0;
            MipSeipSw   <= 1'b0;
            MipStip     <= 1'b0;
            MipSsip     <= 1'b0;
            Mtvec       <= '0;
            Mscratch    <= '0;
            Mepc        <= '0;
            Mcause      <= '0;
            Mtval       <= '0;
            Stvec       <= '0;
            Sscratch    <= '0;
            Sepc        <= '0;
            Scause      <= '0;
            Stval       <= '0;
            Mcycle      <= '0;
            Minstret    <= '0;
            Fflags      <= '0;
            Frm         <= '0;
        end:Reset
        else
        begin
            // Counters. A CSR write to either half of a counter replaces that
            // cycle's increment (Zicsr: "the write is done instead of the
            // increment"), so the increment is suppressed for both halves.
            if(!(CounterWrite && ((CsrIndex == mcycle) || (CsrIndex == mcycleh))))
                Mcycle <= Mcycle + 1'b1;
            if(Retire && !(CounterWrite && ((CsrIndex == minstret) || (CsrIndex == minstreth))))
                Minstret <= Minstret + 1'b1;

            // While STCE = 1 the software STIP bit follows the compare (Spike csrs.cc:1403-1412), so it holds the
            // last compare value once STCE falls (Priv ch. 19 leaves it open)
            if(MenvcfgStce)
                MipStip <= StimecmpHit;

            if(Commit && Wfi && !TrapTaken)
                WfiWait <= 1'b1;
            else if(WfiWake)
                WfiWait <= 1'b0;

            if(Commit && !TrapTaken && FpRegWrite)
                MStatusFS <= 2'b11;

            if(TrapTaken && ToS)
            begin:Trap_Entry_S
                Sepc        <= PC & ~DATA_WIDTH'(3);
                Scause      <= InterruptPending ? {1'b1, InterruptCause[DATA_WIDTH-2:0]}
                                                : ExceptionCause;
                Stval       <= (InterruptPending || CsrIllegal) ? '0 : Address;
                MStatusSPIE <= MStatusSIE;
                MStatusSIE  <= 1'b0;
                MStatusSPP  <= (PrivMode == SupervisorMode);
                PrivMode    <= SupervisorMode;
            end:Trap_Entry_S
            else if(TrapTaken)
            begin:Trap_Entry
                Mepc        <= PC & ~DATA_WIDTH'(3);
                Mcause      <= InterruptPending ? {1'b1, InterruptCause[DATA_WIDTH-2:0]}
                                                : ExceptionCause;
                Mtval       <= (InterruptPending || CsrIllegal) ? '0 : Address;
                MStatusMPIE <= MStatusMIE;
                MStatusMIE  <= 1'b0;
                MStatusMPP  <= PrivMode;
                PrivMode    <= MachineMode;
            end:Trap_Entry
            else if(MretTaken)
            begin:Return_From_Trap
                MStatusMIE  <= MStatusMPIE;
                MStatusMPIE <= 1'b1;
                PrivMode    <= MStatusMPP;
                MStatusMPP  <= UserMode;
                if(MStatusMPP != MachineMode)
                    MStatusMPRV <= 1'b0;
            end:Return_From_Trap
            else if(SretTaken)
            begin:Return_From_S_Trap
                PrivMode    <= MStatusSPP ? SupervisorMode : UserMode;
                MStatusSIE  <= MStatusSPIE;
                MStatusSPIE <= 1'b1;
                MStatusSPP  <= 1'b0;
                MStatusMPRV <= 1'b0;
            end:Return_From_S_Trap
            else if(Commit && CsrAccess && CsrWrite)
            begin:CSR_Access
                case(CsrIndex)
                    fflags:     begin
                                    Fflags <= CsrWriteData[4:0];
                                    MStatusFS <= 2'b11;
                                end
                    frm:        begin
                                    Frm <= CsrWriteData[2:0];
                                    MStatusFS <= 2'b11;
                                end
                    fcsr:       begin
                                    {Frm, Fflags} <= CsrWriteData[7:0];
                                    MStatusFS <= 2'b11;
                                end
                    mstatus:    begin
                                    MStatusMIE  <= CsrWriteData[`MIE];
                                    MStatusMPIE <= CsrWriteData[`MPIE];
                                    MStatusMPP  <= (CsrWriteData[`MPPE:`MPPS] == 2'b11) ? MachineMode :
                                                   (CsrWriteData[`MPPE:`MPPS] == 2'b01) ? SupervisorMode : UserMode;
                                    MStatusMPRV <= CsrWriteData[`MPRV];
                                    MStatusTW   <= CsrWriteData[`TW];
                                    MStatusFS   <= CsrWriteData[`FSE:`FSS];
                                    MStatusSIE  <= CsrWriteData[`SIE];
                                    MStatusSPIE <= CsrWriteData[`SPIE];
                                    MStatusSPP  <= CsrWriteData[`SPP];
                                    MStatusTSR  <= CsrWriteData[`TSR];
                                    MStatusSUM  <= CsrWriteData[`SUM];
                                    MStatusMXR  <= CsrWriteData[`MXR];
                                    MStatusTVM  <= CsrWriteData[`TVM];
                                end
                    sstatus:    begin
                                    MStatusSIE  <= CsrWriteData[`SIE];
                                    MStatusSPIE <= CsrWriteData[`SPIE];
                                    MStatusSPP  <= CsrWriteData[`SPP];
                                    MStatusFS   <= CsrWriteData[`FSE:`FSS];
                                    MStatusSUM  <= CsrWriteData[`SUM];
                                    MStatusMXR  <= CsrWriteData[`MXR];
                                end
                    satp:       if(SatpWrModeOk)
                                begin
                                    SatpMode <= SatpWrMode;
                                    SatpAsid <= SatpWrAsid;
                                    SatpPpn  <= SatpWrPpn;
                                end
                    menvcfg:    begin
                                    MenvcfgFIOM <= CsrWriteData[`FIOM];
                                    if(IS_RV64)
                                        MenvcfgStce <= CsrWriteData[DATA_WIDTH-1];
                                end
                    menvcfgh:   if(!IS_RV64) MenvcfgStce <= CsrWriteData[DATA_WIDTH-1];
                    stimecmp:   Stimecmp[DATA_WIDTH-1:0] <= CsrWriteData;
                    stimecmph:  if(!IS_RV64) Stimecmp[63:32] <= CsrWriteData[31:0];
                    senvcfg:    SenvcfgFIOM <= CsrWriteData[`FIOM];
                    mie:        begin
                                    MieMEIE <= CsrWriteData[`ME_I];
                                    MieMTIE <= CsrWriteData[`MT_I];
                                    MieMSIE <= CsrWriteData[`MS_I];
                                    MieSEIE <= CsrWriteData[`SE_I];
                                    MieSTIE <= CsrWriteData[`ST_I];
                                    MieSSIE <= CsrWriteData[`SS_I];
                                end
                    sie:        begin       // only the delegated bits change
                                    if(Mideleg[2])
                                        MieSEIE <= CsrWriteData[`SE_I];
                                    if(Mideleg[1])
                                        MieSTIE <= CsrWriteData[`ST_I];
                                    if(Mideleg[0])
                                        MieSSIE <= CsrWriteData[`SS_I];
                                end
                    mip:        begin       // M bits follow the lines
                                    MipSeipSw <= CsrWriteData[`SE_I];
                                    if(!MenvcfgStce)    // STIP is read-only while STCE = 1 (Priv §19.1.2)
                                        MipStip <= CsrWriteData[`ST_I];
                                    MipSsip   <= CsrWriteData[`SS_I];
                                end
                    sip:        if(Mideleg[0]) MipSsip <= CsrWriteData[`SS_I];
                    medeleg:    Medeleg <= CsrWriteData[19:0] & MEDELEG_MASK;
                    mideleg:    Mideleg <= {CsrWriteData[`SE_I], CsrWriteData[`ST_I], CsrWriteData[`SS_I]};
                    stvec:      Stvec <= {CsrWriteData[DATA_WIDTH-1:2], 1'b0, CsrWriteData[0]};
                    scounteren: Scounteren <= CsrWriteData[2:0];
                    sscratch:   Sscratch <= CsrWriteData;
                    sepc:       Sepc <= {CsrWriteData[DATA_WIDTH-1:2], 2'b00};
                    scause:     Scause <= CsrWriteData;
                    stval:      Stval <= CsrWriteData;
                    mtvec:      Mtvec <= {CsrWriteData[DATA_WIDTH-1:2], 1'b0, CsrWriteData[0]};
                    mcounteren: Mcounteren <= CsrWriteData[2:0];
                    mscratch:   Mscratch <= CsrWriteData;
                    mepc:       Mepc <= {CsrWriteData[DATA_WIDTH-1:2], 2'b00};
                    mcause:     Mcause <= CsrWriteData;
                    mtval:      Mtval <= CsrWriteData;
                    mcycle:     Mcycle[DATA_WIDTH-1:0] <= CsrWriteData;
                    minstret:   Minstret[DATA_WIDTH-1:0] <= CsrWriteData;
                    mcycleh:    if(!IS_RV64) Mcycle[63:32] <= CsrWriteData[31:0];
                    minstreth:  if(!IS_RV64) Minstret[63:32] <= CsrWriteData[31:0];
                    // misa (WARL, fixed), mstatush, medelegh and the mhpm*
                    // registers ignore writes.
                    // Writes to the read-only space trap in decode.
                    default:
                    begin
                        if (CsrIndex >= pmpcfg0 && int'(CsrIndex) < int'(pmpcfg0) + PMP_ENTRIES/4)
                        begin
                            for (int k = 0; k < DATA_WIDTH/8; k++)
                            begin
                                if (!PmpCfg[4'(PmpCfgFirst + 6'(k))][`PMP_L])
                                    PmpCfg[4'(PmpCfgFirst + 6'(k))] <= PmpCfgWrByte[k];
                            end
                        end
                        if (CsrIndex >= pmpaddr0 && int'(CsrIndex) < int'(pmpaddr0) + PMP_ENTRIES)
                        begin
                            if (!PmpCfg[PmpAddrIdx][`PMP_L] && !PmpAddrNextTorLock)
                                PmpAddr[PmpAddrIdx] <= CsrWriteData[PMP_ADDR_W-1:0];
                        end
                    end
                endcase
            end:CSR_Access
        end
    end:CSR_File

    assign RoundingMode = round_mode_t'(Frm);

endmodule
