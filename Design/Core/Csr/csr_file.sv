import shared_pkg::*;
`include "csr_defs.sv"

// Instantiated in execute_stage as CSR and in csr_top as DUT.
module csr_file
#(
    parameter int DATA_WIDTH = 32,
    parameter int PMP_COUNT  = 16,
    parameter int PMPADDR_W  = 32,
    parameter int ASID_W     = 9,
    parameter int PPN_W      = 22
)
(
    input clk,
    input rst,

    input csr_t CsrOperation,
    input gpr_t Rs,
    input ExcValid,
    input exc_cause_t ExcCause,
    input mret,
    input sret,
    input [DATA_WIDTH-1:0] PC,
    input [DATA_WIDTH-1:0] Address,
    input CsrAccess,
    input [DATA_WIDTH-1:0] CsrIn,
    input Commit,
    input Wfi,
    input SfenceVma,
    input [ASID_W-1:0] SfenceAsid,
    input FpRegWrite,
    input fflags_t FpFlags,
    input [63:0] MTime,

    input TimerInterrupt,
    input ExternalInterrupt,
    input SoftwareInterrupt,
    input SExternalInterrupt,

    input csr_index_t CsrIndex,

    output logic [DATA_WIDTH-1:0] CsrOutPC,
    output logic [DATA_WIDTH-1:0] CsrOut,
    output logic TrapIsSet,
    output logic TrapTaken,
    output logic InterruptPending,
    output round_mode_t RoundingMode,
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
    output logic WfiStall,
    output logic FsOff
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);
    localparam logic [1:0] MXL = IS_RV64 ? 2'd2 : 2'd1;
    localparam logic [DATA_WIDTH-1:0] MISA_VALUE = {MXL, {(DATA_WIDTH-2){1'b0}}}
                                                 | (DATA_WIDTH'(1) << `MISA_A)
                                                 | (DATA_WIDTH'(1) << `MISA_C)
                                                 | (DATA_WIDTH'(1) << `MISA_D)
                                                 | (DATA_WIDTH'(1) << `MISA_I)
                                                 | (DATA_WIDTH'(1) << `MISA_M)
                                                 | (DATA_WIDTH'(1) << `MISA_F)
                                                 | (DATA_WIDTH'(1) << `MISA_S)
                                                 | (DATA_WIDTH'(1) << `MISA_U);
    localparam logic [DATA_WIDTH-1:0] MVENDORID_VALUE = DATA_WIDTH'(32'h48_41_4E_4F);
    localparam logic [DATA_WIDTH-1:0] SSTATUS_MASK = DATA_WIDTH'(IS_RV64 ? 64'h8000_0002_000C_6122
                                                                        : 64'h0000_0000_800C_6122);

    localparam logic [63:0] MSTATUS_UXL64 = 64'd2 << `UXLS;
    localparam logic [63:0] MSTATUS_SXL64 = 64'd2 << `SXLS;
    localparam logic [19:0] MEDELEG_MASK = 20'h8_B3FE;

    logic                  MStatusMIE;
    logic                  MStatusMPIE;
    priv_mode_t            MStatusMPP;
    logic                  MStatusSIE;
    logic                  MStatusSPIE;
    logic                  MStatusSPP;
    logic                  MStatusTSR;
    logic                  MStatusMPRV;
    logic                  MStatusTW;
    logic                  MStatusTVM;
    logic                  MenvcfgFIOM;
    logic                  MenvcfgStce;
    logic [63:0]           Stimecmp;
    logic                  SenvcfgFIOM;
    logic [1:0]            MStatusFS;
    logic [2:0]            Mcounteren;
    logic [2:0]            Scounteren;
    logic [19:0]           Medeleg;
    logic [2:0]            Mideleg;
    logic                  WfiWait;
    logic                  MieMEIE;
    logic                  MieMTIE;
    logic                  MieMSIE;
    logic                  MieSEIE;
    logic                  MieSTIE;
    logic                  MieSSIE;
    logic                  MipSeipSw;
    logic                  MipStip;
    logic                  MipSsip;
    logic                  StimecmpHit;
    logic [DATA_WIDTH-1:0] Mtvec;
    logic [DATA_WIDTH-1:0] Mscratch;
    logic [DATA_WIDTH-1:0] Mepc;
    logic [DATA_WIDTH-1:0] Mcause;
    logic [DATA_WIDTH-1:0] Mtval;
    logic [DATA_WIDTH-1:0] Stvec;
    logic [DATA_WIDTH-1:0] Sscratch;
    logic [DATA_WIDTH-1:0] Sepc;
    logic [DATA_WIDTH-1:0] Scause;
    logic [DATA_WIDTH-1:0] Stval;
    logic [63:0]           Mcycle;
    logic [63:0]           Minstret;
    logic [4:0]            Fflags;
    logic [2:0]            Frm;

    logic [DATA_WIDTH-1:0] MStatusValue;
    logic [DATA_WIDTH-1:0] MieValue;
    logic [DATA_WIDTH-1:0] MipValue;
    logic [DATA_WIDTH-1:0] SstatusValue;
    logic [DATA_WIDTH-1:0] MidelegMask;
    logic [DATA_WIDTH-1:0] CsrBase;
    logic                  CsrExists;
    logic                  CounterGated;
    logic                  PrivIllegal;
    logic                  CsrIllegal;
    logic                  WfiWake;
    logic                  CsrWrite;
    logic [DATA_WIDTH-1:0] CsrWriteData;
    vm_mode_t              SatpWrMode;
    logic [ASID_W-1:0] SatpWrAsid;
    logic [PPN_W-1:0]  SatpWrPpn;
    logic                  SatpWrModeOk;
    logic [DATA_WIDTH-1:0] SatpValue;
    logic [DATA_WIDTH-1:0] Uimm;
    logic                  ExceptionValid;
    logic [DATA_WIDTH-1:0] ExceptionCause;
    logic [DATA_WIDTH-1:0] IrqPendM;
    logic [DATA_WIDTH-1:0] IrqPendS;
    logic [DATA_WIDTH-1:0] IrqSel;
    logic                  IrqToS;
    logic [DATA_WIDTH-1:0] InterruptCause;
    logic                  ToS;
    logic                  MretTaken;
    logic                  SretTaken;
    logic                  Retire;
    logic                  CounterWrite;
    logic                  SatpModeChange;
    logic [7:0]            PmpCfgWrByte [DATA_WIDTH/8];
    logic [3:0]            PmpAddrIdx;
    logic [PMP_COUNT-1:0] PmpLock;
    pmp_address_matching_mode_t PmpMatch [PMP_COUNT];
    logic [1:0]            CsrAccessLevel;
    logic                  TvecVectored;
    logic [DATA_WIDTH-3:0] TvecBase;
    logic                  WrMIE, WrMPIE, WrMPRV, WrTW, WrSIE, WrSPIE, WrSPP, WrTSR, WrSUM, WrMXR, WrTVM;
    logic [1:0]            WrMPP;
    logic [1:0]            WrFS;
    logic                  WrMEI, WrMTI, WrMSI, WrSEI, WrSTI, WrSSI;
    logic                  WrFIOM, WrSTCE;
    logic [4:0]            WrFflags;
    logic [2:0]            WrFrm;
    logic [2:0]            WrCounteren;
    logic [19:0]           WrMedeleg;
    logic [DATA_WIDTH-3:0] WrBase;
    logic [DATA_WIDTH-2:0] WrEpc;
    logic                  WrMode0;
    logic                  PmpAddrNextTorLock;

    logic [5:0] PmpCfgFirst;

    // Selects the first PMP config index and the privilege mode of data accesses, honouring mstatus.MPRV.
    always_comb
    begin
        PmpCfgFirst = {CsrIndex[3:0], 2'b00};
        if (MStatusMPRV)
            DataMode = MStatusMPP;
        else
            DataMode = PrivMode;
    end

    // Assembles the mstatus, sstatus and other CSR read views from the stored fields.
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
        MStatusValue[DATA_WIDTH-1] = (MStatusFS == 2'b11);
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

        MipValue = '0;
        MipValue[`ME_I] = ExternalInterrupt;
        MipValue[`MT_I] = TimerInterrupt;
        MipValue[`MS_I] = SoftwareInterrupt;
        MipValue[`SE_I] = MipSeipSw | SExternalInterrupt;
        StimecmpHit = (MTime >= Stimecmp);
        if (MenvcfgStce)
            MipValue[`ST_I] = StimecmpHit;
        else
            MipValue[`ST_I] = MipStip;
        MipValue[`SS_I] = MipSsip;
    end

    // Decodes PMP lock and match fields, NAPOT masks, the TOR lock of the next entry and the legalised config write bytes.
    always_comb
    begin
        for (int i = 0; i < PMP_COUNT; i++)
        begin
            PmpLock[i]  = PmpCfg[i][`PMP_L];
            PmpMatch[i] = pmp_address_matching_mode_t'(PmpCfg[i][`PMP_AE:`PMP_AS]);
        end
        PmpAddrIdx = CsrIndex[3:0];
        for (int i = 0; i < PMP_COUNT; i++)
        begin
            PmpNapotMask[i] = ~({1'b0, PmpAddr[i]} ^ ({1'b0, PmpAddr[i]} + 1'b1));
        end
        PmpAddrNextTorLock = (PmpAddrIdx != 4'(PMP_COUNT-1)) &&
                             PmpLock[PmpAddrIdx + 4'd1] &&
                             (PmpMatch[PmpAddrIdx + 4'd1] == TOR);
        for (int k = 0; k < DATA_WIDTH/8; k++)
        begin
            logic CfgLock, CfgExec, CfgWrite, CfgRead;
            logic [1:0] CfgMatch;
            CfgLock  = CsrWriteData[8*k + `PMP_L];
            CfgMatch = CsrWriteData[8*k + `PMP_AS +: 2];
            CfgExec  = CsrWriteData[8*k + `PMP_X];
            CfgWrite = CsrWriteData[8*k + `PMP_W];
            CfgRead  = CsrWriteData[8*k + `PMP_R];
            PmpCfgWrByte[k] = {CfgLock, 2'b00, CfgMatch, CfgExec, CfgWrite && CfgRead, CfgRead};
        end
    end

    generate
        if (IS_RV64)
        begin:gen_satp64
            // Splits a satp write into mode, ASID and PPN for RV64 and checks that the mode is supported.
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
            // Splits a satp write into mode, ASID and PPN for RV32.
            always_comb
            begin
                if (CsrWriteData[31])
                    SatpWrMode = Sv32;
                else
                    SatpWrMode = Bare;
                SatpWrAsid   = CsrWriteData[30:22];
                SatpWrPpn    = CsrWriteData[21:0];
                SatpWrModeOk = 1'b1;
                SatpValue    = {SatpMode == Sv32, SatpAsid, SatpPpn};
            end
        end:gen_satp32
    endgenerate

    // Reads the CSR selected by CsrIndex and flags unimplemented addresses.
    always_comb
    begin
        CsrOut = '0;
        CsrExists = 1'b1;
        // Selects the read value of the addressed CSR.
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
            medelegh:   CsrExists = !IS_RV64;
            mideleg:    CsrOut = MidelegMask;
            mie:        CsrOut = MieValue;
            mtvec:      CsrOut = Mtvec;
            mcounteren: CsrOut = DATA_WIDTH'(Mcounteren);
            menvcfg:    begin
                            CsrOut = DATA_WIDTH'(MenvcfgFIOM);
                            if(IS_RV64)
                                CsrOut[DATA_WIDTH-1] = MenvcfgStce;
                        end
            menvcfgh:   begin
                            if(!IS_RV64)
                                CsrOut[DATA_WIDTH-1] = MenvcfgStce;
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
            tselect,
            tdata1,
            tdata2,
            tdata3,
            tinfo:      CsrOut = '0;
            mvendorid:  CsrOut = MVENDORID_VALUE;
            marchid,
            mimpid,
            mhartid:    CsrOut = '0;
            mstatush:   CsrExists = !IS_RV64;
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
                            if (CsrIndex inside {[pmpcfg0:12'h3AF]})
                            begin
                                CsrExists = !IS_RV64 || !CsrIndex[0];
                                if (CsrExists && int'(PmpCfgFirst) < PMP_COUNT)
                                    for (int k = 0; k < DATA_WIDTH/8; k++)
                                        CsrOut[8*k +: 8] = PmpCfg[int'(PmpCfgFirst) + k];
                            end
                            else if (CsrIndex inside {[pmpaddr0:12'h3EF]})
                            begin
                                if (int'(CsrIndex) < int'(pmpaddr0) + PMP_COUNT)
                                    CsrOut = DATA_WIDTH'(PmpAddr[CsrIndex[3:0]]);
                            end
                            else
                                CsrExists = (CsrIndex == 12'h320) ||
                                            ((CsrIndex >= 12'hB03) && (CsrIndex <= 12'hB1F)) ||
                                            ((CsrIndex >= 12'h323) && (CsrIndex <= 12'h33F)) ||
                                            (!IS_RV64 && (CsrIndex >= 12'hB83) && (CsrIndex <= 12'hB9F));
                        end
        endcase
    end

    // Forms the CSR write strobe and write data from the CSR instruction operation.
    always_comb
    begin
        Uimm = DATA_WIDTH'(Rs);
        CsrWrite = 1'b0;
        CsrBase = CsrOut;
        if(CsrIndex == mip)
            CsrBase[`SE_I] = MipSeipSw;
        CsrWriteData = CsrOut;
        // Applies CSRRW, CSRRS, CSRRC and their immediate forms to the old value.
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

    // Splits the CSR write data into the per-CSR register fields.
    always_comb
    begin
        WrMIE       = CsrWriteData[`MIE];
        WrMPIE      = CsrWriteData[`MPIE];
        WrMPP       = CsrWriteData[`MPPE:`MPPS];
        WrFS        = CsrWriteData[`FSE:`FSS];
        WrMPRV      = CsrWriteData[`MPRV];
        WrTW        = CsrWriteData[`TW];
        WrSIE       = CsrWriteData[`SIE];
        WrSPIE      = CsrWriteData[`SPIE];
        WrSPP       = CsrWriteData[`SPP];
        WrTSR       = CsrWriteData[`TSR];
        WrSUM       = CsrWriteData[`SUM];
        WrMXR       = CsrWriteData[`MXR];
        WrTVM       = CsrWriteData[`TVM];
        WrMEI       = CsrWriteData[`ME_I];
        WrMTI       = CsrWriteData[`MT_I];
        WrMSI       = CsrWriteData[`MS_I];
        WrSEI       = CsrWriteData[`SE_I];
        WrSTI       = CsrWriteData[`ST_I];
        WrSSI       = CsrWriteData[`SS_I];
        WrFIOM      = CsrWriteData[`FIOM];
        WrSTCE      = CsrWriteData[DATA_WIDTH-1];
        WrFflags    = CsrWriteData[4:0];
        WrFrm       = CsrWriteData[2:0];
        WrCounteren = CsrWriteData[2:0];
        WrMedeleg   = CsrWriteData[19:0];
        WrBase      = CsrWriteData[DATA_WIDTH-1:2];
        WrEpc       = CsrWriteData[DATA_WIDTH-1:1];
        WrMode0     = CsrWriteData[0];
        CsrAccessLevel = CsrIndex[9:8];
    end

    // Decides illegal CSR access, the exception cause and the pending interrupt selection in the same cycle.
    always_comb
    begin
        CounterGated = CsrAccess &&
                        (
                        (CsrIndex inside {cycle,cycleh} &&
                            ((PrivMode != MachineMode && !Mcounteren[`CY]) || (PrivMode == UserMode && !Scounteren[`CY]))) ||
                        (CsrIndex inside {time_csr, timeh_csr} &&
                            ((PrivMode != MachineMode && !Mcounteren[`TM]) || (PrivMode == UserMode && !Scounteren[`TM]))) ||
                        (CsrIndex inside {instret,  instreth}  &&
                            ((PrivMode != MachineMode && !Mcounteren[`IR]) || (PrivMode == UserMode && !Scounteren[`IR])))
                        );
        PrivIllegal  = (CsrAccess && (CsrAccessLevel > PrivMode)) || 
                        CounterGated ||
                       (CsrAccess && CsrIndex inside {stimecmp, stimecmph} && PrivMode == SupervisorMode &&
                            (!MenvcfgStce || !Mcounteren[`TM])) ||
                       (mret && (PrivMode != MachineMode)) ||
                       (sret && ((PrivMode == UserMode) || ((PrivMode == SupervisorMode) && MStatusTSR))) ||
                       (Wfi && (PrivMode != MachineMode) && (MStatusTW || PrivMode == UserMode)) ||
                       (CsrAccess && CsrIndex inside {fflags, frm, fcsr} && MStatusFS == 2'b00) ||
                       (SfenceVma && (PrivMode == UserMode || (PrivMode == SupervisorMode && MStatusTVM))) ||
                       (CsrAccess && CsrIndex == satp && PrivMode == SupervisorMode && MStatusTVM);
        CsrIllegal   = (CsrAccess && !CsrExists) || PrivIllegal;
        ExceptionValid = ExcValid || CsrIllegal;
        if (CsrIllegal)
            ExceptionCause = DATA_WIDTH'(IllegalInstr);
        else
            ExceptionCause = DATA_WIDTH'(ExcCause);

        IrqPendM = MipValue & MieValue & ~MidelegMask &
                   {DATA_WIDTH{MStatusMIE || (PrivMode != MachineMode)}};
        IrqPendS = MipValue & MieValue & MidelegMask &
                   {DATA_WIDTH{(PrivMode == UserMode) || (PrivMode == SupervisorMode && MStatusSIE)}};
        if (|IrqPendM)
            IrqSel = IrqPendM;
        else
            IrqSel = IrqPendS;
        IrqToS   = !(|IrqPendM) && (|IrqPendS);
        InterruptPending = |IrqSel;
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

        ToS = 1'b0;
        if (PrivMode != MachineMode)
        begin
            if (InterruptPending)
                ToS = IrqToS;
            else
                ToS = (ExceptionCause[4:0] < 5'd20) && Medeleg[ExceptionCause[4:0]];
        end
    end

    // Derives the trap, return, retire and TLB flush strobes of a committed instruction.
    always_comb
    begin
        TrapTaken = Commit && (InterruptPending || ExceptionValid);
        MretTaken = Commit && mret && !TrapTaken;
        SretTaken = Commit && sret && !TrapTaken;
        TrapIsSet = TrapTaken || MretTaken || SretTaken;
        Retire    = Commit && !TrapTaken;
        CounterWrite = Commit && !TrapTaken && !mret && CsrAccess && CsrWrite;
        SatpModeChange  = CsrAccess && CsrWrite && CsrIndex == satp && SatpWrModeOk && SatpWrMode != SatpMode;
        TLBFlush        = Commit && !TrapTaken && (SfenceVma || SatpModeChange);
        TLBFlushAnyVA   = !SfenceVma || (CsrIn == '0);
        TLBFlushAnyAsid = !SfenceVma || (SfenceAsid == '0);

        WfiWake  = |(MipValue & MieValue);
        WfiStall = WfiWait && !WfiWake;
        FsOff = (MStatusFS == 2'b00);

        if (ToS)
        begin
            TvecVectored = Stvec[`MTVEC_MODE_START];
            TvecBase     = Stvec[DATA_WIDTH-1:2];
        end
        else
        begin
            TvecVectored = Mtvec[`MTVEC_MODE_START];
            TvecBase     = Mtvec[DATA_WIDTH-1:2];
        end
        if (SretTaken)
            CsrOutPC = Sepc;
        else
            CsrOutPC = Mepc;
        if(TrapTaken)
        begin
            CsrOutPC = {TvecBase, 2'b00};
            if(InterruptPending && TvecVectored)
                CsrOutPC = CsrOutPC + (InterruptCause << 2);
        end
    end

    // Updates the CSR registers, privilege mode and trap state on reset and on commit.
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
            for (int i = 0; i < PMP_COUNT; i++)
            begin
                if (i == 0)
                begin
                    PmpCfg[i]  <= 8'h1F;
                    PmpAddr[i] <= '1;
                end
                else
                begin
                    PmpCfg[i]  <= '0;
                    PmpAddr[i] <= '0;
                end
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
            if(!(CounterWrite && ((CsrIndex == mcycle) || (CsrIndex == mcycleh))))
                Mcycle <= Mcycle + 1'b1;
            if(Retire && !(CounterWrite && ((CsrIndex == minstret) || (CsrIndex == minstreth))))
                Minstret <= Minstret + 1'b1;

            if(MenvcfgStce)
                MipStip <= StimecmpHit;

            if(Commit && Wfi && !TrapTaken)
                WfiWait <= 1'b1;
            else if(WfiWake)
                WfiWait <= 1'b0;

            if(Commit && !TrapTaken && (FpRegWrite || (|FpFlags)))
                MStatusFS <= 2'b11;

            if(Commit && !TrapTaken)
                Fflags <= Fflags | 5'(FpFlags);

            if(TrapTaken && ToS)
            begin:Trap_Entry_S
                Sepc        <= PC & ~DATA_WIDTH'(1);
                if (InterruptPending)
                    Scause <= {1'b1, InterruptCause[DATA_WIDTH-2:0]};
                else
                    Scause <= ExceptionCause;
                if (InterruptPending || CsrIllegal)
                    Stval <= '0;
                else
                    Stval <= Address;
                MStatusSPIE <= MStatusSIE;
                MStatusSIE  <= 1'b0;
                MStatusSPP  <= (PrivMode == SupervisorMode);
                PrivMode    <= SupervisorMode;
            end:Trap_Entry_S
            else if(TrapTaken)
            begin:Trap_Entry
                Mepc        <= PC & ~DATA_WIDTH'(1);
                if (InterruptPending)
                    Mcause <= {1'b1, InterruptCause[DATA_WIDTH-2:0]};
                else
                    Mcause <= ExceptionCause;
                if (InterruptPending || CsrIllegal)
                    Mtval <= '0;
                else
                    Mtval <= Address;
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
                if (MStatusSPP)
                    PrivMode <= SupervisorMode;
                else
                    PrivMode <= UserMode;
                MStatusSIE  <= MStatusSPIE;
                MStatusSPIE <= 1'b1;
                MStatusSPP  <= 1'b0;
                MStatusMPRV <= 1'b0;
            end:Return_From_S_Trap
            else if(Commit && CsrAccess && CsrWrite)
            begin:CSR_Access
                // Writes the addressed CSR from the write data on a committed CSR instruction.
                case(CsrIndex)
                    fflags:     begin
                                    Fflags <= WrFflags;
                                    MStatusFS <= 2'b11;
                                end
                    frm:        begin
                                    Frm <= WrFrm;
                                    MStatusFS <= 2'b11;
                                end
                    fcsr:       begin
                                    {Frm, Fflags} <= CsrWriteData[7:0];
                                    MStatusFS <= 2'b11;
                                end
                    mstatus:    begin
                                    MStatusMIE  <= WrMIE;
                                    MStatusMPIE <= WrMPIE;
                                    if (WrMPP == 2'b11)
                                        MStatusMPP <= MachineMode;
                                    else if (WrMPP == 2'b01)
                                        MStatusMPP <= SupervisorMode;
                                    else
                                        MStatusMPP <= UserMode;
                                    MStatusMPRV <= WrMPRV;
                                    MStatusTW   <= WrTW;
                                    MStatusFS   <= WrFS;
                                    MStatusSIE  <= WrSIE;
                                    MStatusSPIE <= WrSPIE;
                                    MStatusSPP  <= WrSPP;
                                    MStatusTSR  <= WrTSR;
                                    MStatusSUM  <= WrSUM;
                                    MStatusMXR  <= WrMXR;
                                    MStatusTVM  <= WrTVM;
                                end
                    sstatus:    begin
                                    MStatusSIE  <= WrSIE;
                                    MStatusSPIE <= WrSPIE;
                                    MStatusSPP  <= WrSPP;
                                    MStatusFS   <= WrFS;
                                    MStatusSUM  <= WrSUM;
                                    MStatusMXR  <= WrMXR;
                                end
                    satp:       if(SatpWrModeOk)
                                begin
                                    SatpMode <= SatpWrMode;
                                    SatpAsid <= SatpWrAsid;
                                    SatpPpn  <= SatpWrPpn;
                                end
                    menvcfg:    begin
                                    MenvcfgFIOM <= WrFIOM;
                                    if(IS_RV64)
                                        MenvcfgStce <= WrSTCE;
                                end
                    menvcfgh:   if(!IS_RV64) MenvcfgStce <= WrSTCE;
                    stimecmp:   Stimecmp[DATA_WIDTH-1:0] <= CsrWriteData;
                    stimecmph:  if(!IS_RV64) Stimecmp[63:32] <= CsrWriteData[31:0];
                    senvcfg:    SenvcfgFIOM <= WrFIOM;
                    mie:        begin
                                    MieMEIE <= WrMEI;
                                    MieMTIE <= WrMTI;
                                    MieMSIE <= WrMSI;
                                    MieSEIE <= WrSEI;
                                    MieSTIE <= WrSTI;
                                    MieSSIE <= WrSSI;
                                end
                    sie:        begin
                                    if(Mideleg[2])
                                        MieSEIE <= WrSEI;
                                    if(Mideleg[1])
                                        MieSTIE <= WrSTI;
                                    if(Mideleg[0])
                                        MieSSIE <= WrSSI;
                                end
                    mip:        begin
                                    MipSeipSw <= WrSEI;
                                    if(!MenvcfgStce)
                                        MipStip <= WrSTI;
                                    MipSsip   <= WrSSI;
                                end
                    sip:        if(Mideleg[0]) MipSsip <= WrSSI;
                    medeleg:    Medeleg <= WrMedeleg & MEDELEG_MASK;
                    mideleg:    Mideleg <= {WrSEI, WrSTI, WrSSI};
                    stvec:      Stvec <= {WrBase, 1'b0, WrMode0};
                    scounteren: Scounteren <= WrCounteren;
                    sscratch:   Sscratch <= CsrWriteData;
                    sepc:       Sepc <= {WrEpc, 1'b0};
                    scause:     Scause <= CsrWriteData;
                    stval:      Stval <= CsrWriteData;
                    mtvec:      Mtvec <= {WrBase, 1'b0, WrMode0};
                    mcounteren: Mcounteren <= WrCounteren;
                    mscratch:   Mscratch <= CsrWriteData;
                    mepc:       Mepc <= {WrEpc, 1'b0};
                    mcause:     Mcause <= CsrWriteData;
                    mtval:      Mtval <= CsrWriteData;
                    mcycle:     Mcycle[DATA_WIDTH-1:0] <= CsrWriteData;
                    minstret:   Minstret[DATA_WIDTH-1:0] <= CsrWriteData;
                    mcycleh:    if(!IS_RV64) Mcycle[63:32] <= CsrWriteData[31:0];
                    minstreth:  if(!IS_RV64) Minstret[63:32] <= CsrWriteData[31:0];
                    default:
                    begin
                        if (CsrIndex >= pmpcfg0 && int'(CsrIndex) < int'(pmpcfg0) + PMP_COUNT/4)
                        begin
                            for (int k = 0; k < DATA_WIDTH/8; k++)
                            begin
                                if (!PmpLock[4'(PmpCfgFirst + 6'(k))])
                                    PmpCfg[4'(PmpCfgFirst + 6'(k))] <= PmpCfgWrByte[k];
                            end
                        end
                        if (CsrIndex >= pmpaddr0 && int'(CsrIndex) < int'(pmpaddr0) + PMP_COUNT)
                        begin
                            if (!PmpLock[PmpAddrIdx] && !PmpAddrNextTorLock)
                                PmpAddr[PmpAddrIdx] <= CsrWriteData[PMPADDR_W-1:0];
                        end
                    end
                endcase
            end:CSR_Access
        end
    end:CSR_File

    // Converts the stored frm field to the FPU rounding mode.
    always_comb
    begin
        RoundingMode = round_mode_t'(Frm);
    end

endmodule
