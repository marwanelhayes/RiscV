"""One-line RTL mutants of the B4, B5, B6 and B7 blocks: build, run and check them all.

  python3 Scripts/mk_mutants.py verify <repo>                every row's `old` matches the repo exactly once; no trees, no sims
  python3 Scripts/mk_mutants.py build <repo> <outdir>        one tree per mutant (+ 'baseline'), each differs by exactly one line
  python3 Scripts/mk_mutants.py run   <outdir> [JOBS] [PAR]  baseline first and alone, then the mutants, PAR regressions at once
                                                             with JOBS sims each (defaults JOBS=10 PAR=1; PAR*JOBS <= 10, the cap)
  python3 Scripts/mk_mutants.py check <outdir>               CAUGHT / SURVIVED per mutant from <tree>/logs; exit 1 if any SURVIVED

<outdir> must be on the real disk (not /tmp: a 7 GB tmpfs), e.g. /home/marwan-ahmed/.claude/jobs/3e8e7fb7/tmp/mutants
(~110 trees of ~25 MB). build wipes the trees it makes, so rerun build only to start over.

run executes, per tree (own Scratch, deleted afterwards):
  <tree>/Scripts/regress.sh -s 1234 -x "32 64" -t "<tops of the row>" [-c when the row expects COMPLIANCE] [-S]
The pseudo-top `soc` in a row's tops is not a -t top: it becomes the -S flag (SoC directed suite on soc_top).
The baseline runs the union of all tops with -c and -S. A mutant's regression is stopped early (whole process group)
as soon as one live log holds an expected error ID that the baseline log does not: it is CAUGHT already, so the
rest only costs time. A mutant that is never caught still runs to the end. The logs go to <tree>/logs/x32, x64. A tree that already has
logs/ is skipped, so a killed run resumes (a half-written logs.part is redone). With PAR > 1 the live logs of all running
mutants are polled every 30 s; RAM is the limit (each vsim ~0.8-1 GB), hence the PAR*JOBS cap.

A mutant is CAUGHT when any of its logs has >= 1 UVM_ERROR/UVM_FATAL under one of its expected IDs.
Directed/compliance tests and SVAs report a failure once, so one hit is enough. An ID that already fails in the
same baseline log (the known rv*uf / ma_data compliance fails) does not count. A SoC directed test reports under
`soc_test` (finisher fail code, no finisher write, UART text differs) or ISS_CHK / SPIKE_CHK / an SVA ID.
"""
import collections, glob, os, re, shutil, signal, subprocess, sys, time

LOCKSTEP = ('ISS_CHK', 'SPIKE_CHK')
CSR_ENV = ('csr_scoreboard', 'csr_reg_checker')
C = ('COMPLIANCE',)
CSRF, HAZ, MEMS, EXE, FET, PROC = (p + '/' + f + '.sv' for p, f in
    (('Design/Core/Csr', 'csr_file'), ('Design/Core/Pipeline', 'hazard_unit'), ('Design/Core/Pipeline', 'memory_stage'),
     ('Design/Core/Pipeline', 'execute_stage'), ('Design/Core/Pipeline', 'fetch_stage'), ('Design/Core', 'riscv_processor')))
TLB, PTW, PMP = ('Design/Core/Mmu/' + f + '.sv' for f in ('tlb', 'ptw', 'pmp'))
CT = 'csr_top risc_top'
SOCF = ('soc_test',) + LOCKSTEP                     # SoC directed test: wrong finisher result, or lock-step mismatch
BUSF = ('bus_scoreboard', 'bus_driver')
RAL = ('uvm_reg_hw_reset_seq', 'uvm_reg_access_seq', 'uvm_reg_bit_bash_seq')
PMAF, ARB, UCP, BRG, DEC, ROM, FIN, CLINT, PLIC, UART = (
    'Design/' + p + '.sv' for p in ('Core/Mmu/pma', 'Core/axi_arbiter', 'Core/Cache/uncached_port',
    'Interconnect/axi_apb_bridge', 'Interconnect/axi_decoder', 'Peripherals/boot_rom', 'Peripherals/sim_finisher',
    'Peripherals/clint', 'Peripherals/plic', 'Peripherals/uart_16550'))
# name, file, line (only used when the text occurs more than once), old, new, expected error IDs, tops that must catch it
M = [
 # ---- B4 (csr_file.sv) ----
 ('tos_m',     CSRF, 372, 'ToS = (PrivMode != MachineMode) &&', 'ToS = 1\'b1 &&', C + LOCKSTEP, CT),
 ('sie_noand', CSRF, 223, 'CsrOut = MieValue & MidelegMask;', 'CsrOut = MieValue;', C + LOCKSTEP + CSR_ENV, CT),
 ('ens_m',     CSRF, 353, '(PrivMode == SupervisorMode && MStatusSIE)', 'MStatusSIE', LOCKSTEP + CSR_ENV + ('SVA_CSR',), CT),
 ('sret_tsr',  CSRF, None, '((PrivMode == SupervisorMode) && MStatusTSR)', '1\'b0', C + LOCKSTEP + CSR_ENV, CT),
 ('sret_spp',  CSRF, 628, "MStatusSPP  <= 1'b0;", 'MStatusSPP  <= MStatusSPP;', C + ('SVA_CSR',) + LOCKSTEP, CT),
 ('sret_mprv', CSRF, 629, "MStatusMPRV <= 1'b0;", 'MStatusMPRV <= MStatusMPRV;', C + LOCKSTEP, CT),
 ('mip_base',  CSRF, None, 'CsrBase[`SE_I] = MipSeipSw;', 'CsrBase[`SE_I] = MipValue[`SE_I];', C + LOCKSTEP + CSR_ENV, CT),
 ('cnt_scen',  CSRF, 331, ' || (PrivMode == UserMode && !Scounteren[`CY])', '', C + LOCKSTEP, CT),
 ('cnt_mcen',  CSRF, 331, '(PrivMode != MachineMode && !Mcounteren[`CY])', '(PrivMode == UserMode && !Mcounteren[`CY])', C + LOCKSTEP, CT),
 ('ecall_s',   EXE,  None, 'SupervisorMode: ExcCauseE = EcallS;', 'SupervisorMode: ExcCauseE = EcallM;', LOCKSTEP, CT),
 ('med_b11',   CSRF, None, "MEDELEG_MASK = 20'h8_B3FF;", "MEDELEG_MASK = 20'h8_BBFF;", C + LOCKSTEP, CT),
 ('med_b19',   CSRF, None, "MEDELEG_MASK = 20'h8_B3FF;", "MEDELEG_MASK = 20'h0_B3FF;", C + LOCKSTEP, CT),
 ('stval_ill', CSRF, 597, '(InterruptPending || CsrIllegal) ?', 'InterruptPending ?', LOCKSTEP + ('SVA_CSR',), CT),
 ('wfi_u',     CSRF, 341, '(MStatusTW || PrivMode == UserMode)', 'MStatusTW', C + LOCKSTEP, CT),
 ('irq_order', CSRF, 354, 'IrqSel   = (|IrqPendM) ? IrqPendM : IrqPendS;', 'IrqSel   = IrqPendM | IrqPendS;', C + CSR_ENV, CT),
 ('fs_off',    CSRF, 342, '(FpOp && MStatusFS == 2\'b00) ||', '', LOCKSTEP + CSR_ENV, CT),
 # ---- B5.0 trap commit in MEM ----
 ('flushw',    HAZ,  None, 'assign FlushW = TrapTakenM;', "assign FlushW = 1'b0;", LOCKSTEP + ('SVA_HAZARD',), 'hazard_top risc_top'),
 ('accessm',   MEMS, None, 'assign AccessM    = !TrapPendingM;', "assign AccessM    = 1'b1;", LOCKSTEP + ('SVA_MEMORY',), 'mem_top risc_top'),
 ('int_ext',   EXE,  None, '.ExternalInterrupt(ExternalInterruptM),', '.ExternalInterrupt(ExternalInterrupt),', LOCKSTEP, 'risc_top'),
 ('int_tmr',   EXE,  None, '.TimerInterrupt(TimerInterruptM),', '.TimerInterrupt(TimerInterrupt),', LOCKSTEP, 'risc_top'),
 ('int_sw',    EXE,  None, '.SoftwareInterrupt(SoftwareInterruptM),', '.SoftwareInterrupt(SoftwareInterrupt),', LOCKSTEP, 'risc_top'),
 ('int_sext',  EXE,  None, '.SExternalInterrupt(SExternalInterruptM),', '.SExternalInterrupt(SExternalInterrupt),', LOCKSTEP, 'risc_top'),
 ('div_start', EXE,  None, '.start(DivE && !ValidM),', '.start(DivE),', LOCKSTEP + ('execute_scoreboard',), 'execute_top risc_top'),
 ('fpu_valid', EXE,  None, '.valid(FPUValidE & ValidE & !FPUDoneE & !ValidM),', '.valid(FPUValidE & ValidE & !FPUDoneE),', LOCKSTEP + ('execute_scoreboard',), 'execute_top risc_top'),
 ('flushm_trap', HAZ, None, 'FlushM = TrapIsSet || SerializeM ||', 'FlushM = SerializeM ||', LOCKSTEP, 'risc_top'),
 ('commit_stall', EXE, None, '.Commit(ValidM && !StallM),', '.Commit(ValidM),', ('SVA_CSR', 'SVA_COMMIT') + LOCKSTEP, 'risc_top'),
 ('epc_pc4',   EXE,  None, ".PC(PCPlus4M - DATA_WIDTH'(4)),", '.PC(PCPlus4M),', LOCKSTEP, 'risc_top'),
 ('restart_tgt', PROC, None, '.PCBranchE(RestartM ? PCPlus4M : PCTargetE),', '.PCBranchE(PCTargetE),', LOCKSTEP, 'risc_top'),
 # ---- B5.M out-of-RAM access faults (st_cause below is also the B6.1 "store fault reported as cause 5" row) ----
 ('fexc_ram',  FET,  None, '(!FetchPmpAllow || !FetchPmaExecutable)', '!FetchPmpAllow', C + LOCKSTEP, 'risc_top'),
 ('fexc_nop',  FET,  None, 'InstructionD <= FetchExcF ? NOP : InstructionF;', 'InstructionD <= InstructionF;', C + ('fetch_scoreboard', 'SVA_FETCH'), 'risc_top'),
 ('st_cause',  MEMS, None, 'StorePageFault : StoreAccessFault)', 'StorePageFault : LoadAccessFault)', LOCKSTEP, 'risc_top'),
 ('sc_ram',    MEMS, None, '!DataPmaExists ||', '(!DataPmaExists && !(AmoM && AmoOpM == AMO_SC && !ScOkM)) ||', C + LOCKSTEP + ('mem_scoreboard',), 'risc_top'),
 ('dexc_wr',   MEMS, None, 'CacheWriteEnM = AccessOkM && MemWriteM', 'CacheWriteEnM = AccessM && MemWriteM', LOCKSTEP + ('SVA_MEMORY',), 'mem_top risc_top'),
 # ---- B5.1 tlb.sv ----
 ('tlb_mega',  TLB,  None, '(((VPN[i] ^ LookupVPN) & ~level_mask(Level[i])) == \'0)', '((VPN[i] ^ LookupVPN) == \'0)', ('tlb_scoreboard',), 'tlb_top'),
 ('tlb_ufault', TLB, None, '(FlagU && (IsFetch || !Sum))', '(FlagU && !Sum)', ('tlb_scoreboard',), 'tlb_top'),
 ('tlb_mxr',   TLB,  None, '!(FlagR || (Mxr && FlagX))', '!FlagR', ('tlb_scoreboard',), 'tlb_top'),
 ('tlb_ad',    TLB,  None, '!FlagA || (IsStore && !FlagD)', '!FlagA', ('tlb_scoreboard',), 'tlb_top'),
 ('tlb_flush', TLB,  None, 'Valid <= Valid & ~FlushHit;', 'Valid <= Valid;', ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top'),
 ('tlb_ptr',   TLB,  None, 'Ptr        <= Ptr + 1\'b1;', 'Ptr        <= Ptr;', ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top'),
 # ---- B5.2 ptw.sv ----
 ('ptw_r0w1',  PTW,  None, '!Valid || (!Readable && Writable) ||', '!Valid ||', ('ptw_scoreboard',), 'ptw_top'),
 ('ptw_ptr0',  PTW,  None, "Pointer && (Level != 3'd0) && !(", 'Pointer && !(', ('ptw_scoreboard', 'SVA_PTW'), 'ptw_top'),
 ('ptw_nlad',  PTW,  None, ' && !(Dirty || Accessed || User);', ';', ('ptw_scoreboard', 'ptw_interface', 'SVA_PTW'), 'ptw_top'),
 ('ptw_mega',  PTW,  None, '!Pointer && !Misaligned;', '!Pointer;', ('ptw_scoreboard',), 'ptw_top'),
 ('ptw_idx',   PTW,  None, 'MMU_IDX_W\'(VA >> (Level * MMU_IDX_W))', 'MMU_IDX_W\'(VA)', ('ptw_scoreboard', 'SVA_PTW'), 'ptw_top'),
 ('ptw_prio',  PTW,  None, 'ForI  <= !ReqD;', 'ForI  <= ReqI;', ('ptw_scoreboard',), 'ptw_top'),
 # ---- B5.3 rows MMU integration (DataMode/fetch-DataMode rows = pmp_mprv/pmp_fetch below) ----
 ('tlbf_satp', CSRF, None, '(SfenceVma || SatpModeChange)', '(SfenceVma)', C + LOCKSTEP + CSR_ENV + ('SVA_CSR',), CT),
 ('sfence_ser', EXE, None, '(CsrAccessM || WfiM || SFenceVmaM)', '(CsrAccessM || WfiM)', C + LOCKSTEP + ('execute_scoreboard',), 'execute_top risc_top'),
 ('tvm_satp',  CSRF, None, '(CsrAccess && CsrIndex == satp && PrivMode == SupervisorMode && MStatusTVM)', "1'b0", C + LOCKSTEP + CSR_ENV, CT),
 ('med_b13',   CSRF, None, "MEDELEG_MASK = 20'h8_B3FF;", "MEDELEG_MASK = 20'h8_93FF;", C + LOCKSTEP + CSR_ENV, CT),
 ('pf_cause',  MEMS, None, '(DataPageM ? LoadPageFault : LoadAccessFault)', '(DataPageM ? LoadAccessFault : LoadPageFault)', C + LOCKSTEP + ('mem_scoreboard',), 'mem_top risc_top'),
 ('ptw_pmp',   MEMS, None, 'assign PtwAddrFault  = !DataPmpAllow ||', 'assign PtwAddrFault  =', C + LOCKSTEP + ('mem_scoreboard',), 'mem_top risc_top'),
 ('itlb_wait', MEMS, None, 'assign ITLBWaitF  = ITLBMissF && !PtwFreeM;', "assign ITLBWaitF  = 1'b0;", C + LOCKSTEP + ('mem_scoreboard', 'SVA_MEMORY'), 'mem_top risc_top'),
 ('res_va',    MEMS, None, 'ResAddr <= PAddrM;', 'ResAddr <= ALUOutM;', C + LOCKSTEP + ('mem_scoreboard',), 'mem_top risc_top'),
 # ---- execute env AmoM/AmoOpM check (execute_top alone must catch them) ----
 ('amo_m',     EXE,  None, 'AmoM <= AmoE;', "AmoM <= 1'b0;", ('execute_scoreboard', 'SVA_EXECUTE'), 'execute_top'),
 ('amo_op',    EXE,  None, 'AmoOpM <= AmoOpE;', 'AmoOpM <= AMO_ADD;', ('execute_scoreboard', 'SVA_EXECUTE'), 'execute_top'),
 ('amo_flush', EXE,  466,  'AmoM <= 0;', 'AmoM <= AmoE;', ('execute_scoreboard', 'SVA_EXECUTE'), 'execute_top'),
 # ---- B6.1 PMP (st_cause above is its 'store fault reported as cause 5' row) ----
 ('pmp_r0w1',  CSRF, None, 'CfgWrite && CfgRead, CfgRead}', 'CfgWrite, CfgRead}', C + LOCKSTEP + CSR_ENV, CT),
 ('pmp_lockcfg', CSRF, None, "if (!PmpCfg[4'(PmpCfgFirst + 6'(k))][`PMP_L])", "if (1'b1)", C + LOCKSTEP + CSR_ENV, CT),
 ('pmp_torlock', CSRF, None, ' && !PmpAddrNextTorLock)', ')', C + LOCKSTEP + CSR_ENV, CT),
 ('pmp_torlo', PMP,  None, 'PmpAddr[i-1]', 'PmpAddr[i]', C + LOCKSTEP + ('pmp_scoreboard',), 'pmp_top risc_top'),
 ('pmp_napot', PMP,  None, '(PmpAddr[i] ^ (PmpAddr[i] + 1\'b1))', '(PmpAddr[i] & ~(PmpAddr[i] + 1\'b1))', C + ('pmp_scoreboard',), 'pmp_top risc_top'),
 ('pmp_prio',  PMP,  None, 'for (int i = ENTRIES-1; i >= 0; i--)', 'for (int i = 0; i < ENTRIES; i++)', C + ('pmp_scoreboard',), 'pmp_top risc_top'),
 ('pmp_nomatch', PMP, None, 'Allow = (Mode == MachineMode);', "Allow = 1'b1;", C + ('pmp_scoreboard', 'SVA_PMP'), 'pmp_top risc_top'),
 ('pmp_mlock', PMP,  None, '(Mode == MachineMode && !CfgLock[i])', '(Mode == MachineMode)', C + LOCKSTEP + ('pmp_scoreboard',), 'pmp_top risc_top'),
 ('pmp_hi',    PMP,  None, 'Allow = Lo[i] && Hi[i] &&', 'Allow = (Lo[i] || Hi[i]) &&', C + ('pmp_scoreboard',), 'pmp_top risc_top'),
 ('pmp_mprv',  PROC, 573,  '.DataMode(DataMode),', '.DataMode(PrivMode),', C + LOCKSTEP, 'risc_top'),
 ('pmp_fetch', PROC, 307,  '.PrivMode(PrivMode),', '.PrivMode(DataMode),', C + LOCKSTEP, 'risc_top'),
 ('pmp_reset', CSRF, None, "PmpCfg[i]  <= (i == 0) ? 8'h1F : '0;", "PmpCfg[i]  <= '0;", C + LOCKSTEP, CT),
 ('pmp_serial', EXE, None, '(CsrAccessM || WfiM || SFenceVmaM)', '(WfiM || SFenceVmaM)', C + ('execute_scoreboard',), 'risc_top'),
 # ---- B5.4 Sv39/48/57 + ASID/G (card Documentation/Notes/blocks/B5.4.md, mutation table) ----
 ('ptw_start', PTW,  None, "3'(vm_levels(SatpMode) - 1)", "3'(vm_levels(SatpMode) - 2)", C + LOCKSTEP + ('ptw_scoreboard', 'SVA_PTW'), 'ptw_top risc_top'),
 ('ptw_seg1',  PTW,  139,  '(Level * MMU_IDX_W)', "((Level + 3'd1) * MMU_IDX_W)", C + LOCKSTEP + ('ptw_scoreboard', 'SVA_PTW'), 'ptw_top risc_top'),
 ('ptw_resv',  PTW,  None, " || Napot || (Pbmt != 2'b00) || (Reserved != 7'b0)", '', C + LOCKSTEP + ('ptw_scoreboard',), 'ptw_top risc_top'),
 ('ptw_misal1', PTW, None, "Misaligned = (PhysPageNum & SuperMask) != '0;", "Misaligned = (Level == 3'd1) && ((PhysPageNum & SuperMask) != '0);", C + LOCKSTEP + ('ptw_scoreboard',), 'ptw_top risc_top'),
 ('ptw_asid',  PTW,  None, 'RefillAsid  = Asid;', 'RefillAsid  = SatpAsid;', ('ptw_scoreboard', 'SVA_PTW'), 'ptw_top'),
 ('tlb_asid',  TLB,  None, '(Global[i] || (Asid[i] == SatpAsid))', "(Global[i] || 1'b1)", C + LOCKSTEP + ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top risc_top'),
 ('tlb_global', TLB, None, '(Global[i] || (Asid[i] == SatpAsid))', '((Asid[i] == SatpAsid))', C + LOCKSTEP + ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top risc_top'),
 ('tlb_flg',   TLB,  None, '(FlushAnyAsid || (!Global[i] && (Asid[i] == FlushAsid)))', '((!Global[i] && (Asid[i] == FlushAsid)))', ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top'),
 ('tlb_ppnmask', TLB, None, 'level_mask(Level[HitIdx])', "level_mask(Level[HitIdx] - 3'd1)", C + LOCKSTEP + ('tlb_scoreboard',), 'tlb_top risc_top'),
 ('tlb_vafault', TLB, None, 'VAFault = (DATA_WIDTH == 64) &&', "VAFault = 1'b0 &&", C + LOCKSTEP + ('tlb_scoreboard', 'SVA_TLB'), 'tlb_top risc_top'),
 ('satp_warl', CSRF, None, 'SatpWrModeOk = SatpWrMode inside {Bare, Sv39, Sv48, Sv57};', "SatpWrModeOk = 1'b1;", C + LOCKSTEP + CSR_ENV + ('SVA_CSR',), CT),
 ('satp_same', CSRF, None, '&& SatpWrModeOk && SatpWrMode != SatpMode;', '&& SatpWrModeOk;', CSR_ENV + ('SVA_CSR',), 'csr_top'),
 ('ptw_pte4',  MEMS, None, '.Double(PTWBusy ? (DATA_WIDTH == 64) :', ".Double(PTWBusy ? 1'b0 :", C + LOCKSTEP + ('mem_scoreboard', 'SVA_MEMORY'), 'mem_top risc_top'),

 # ---- B7 (card Documentation/Notes/blocks/B7.md, "Mutation proof"); top 'soc' = regress.sh -S (SoC directed suite on soc_top) ----
 ('pma_io_cache', PMAF, None, 'Cacheable  = InRom || InMem;', 'Cacheable  = InIo || InRom || InMem;', ('SVA_MEMORY', 'mem_scoreboard') + SOCF, 'mem_top soc'),
 ('pma_io_exec', PMAF, None, 'Executable = InRom || InMem;', 'Executable = InIo || InRom || InMem;', SOCF, 'soc'),
 ('pma_io_amo', PMAF, None, 'AmoOk      = InMem;', 'AmoOk      = InMem || InIo;', ('mem_scoreboard', 'SVA_MEMORY') + SOCF, 'mem_top soc'),
 ('pma_rom_wr', PMAF, None, 'Writable   = InIo || InMem;', 'Writable   = InIo || InRom || InMem;', SOCF, 'soc'),
 ('ptw_cacheable', MEMS, None, ' || !DataPmaCacheable;', ';', SOCF, 'soc'),
 ('arb_readi', ARB,  None, '(ReadI || ReadD) && MRRValid && MRReady && MRRLast;', '(ReadI || ReadD) && MRRValid && MRReady && (MRRLast || ReadI);', ('SVA_ARBITER', 'SVA_AXI') + LOCKSTEP, 'risc_top'),
 ('arb_idle_i', ARB, None, 'MARValid  = (ReadI && IMARValid)', 'MARValid  = ((ReadI || State == ArbIdle) && IMARValid)', ('SVA_ARBITER',), 'risc_top'),
 ('uc_arlen',  UCP,  None, 'assign MARLen   = 8\'d0;', 'assign MARLen   = 8\'d1;', ('SVA_MEMORY', 'SVA_AXI', 'SVA_BUS') + SOCF, 'mem_top soc'),
 ('uc_wstrb',  UCP,  None, 'assign MWStrb   = ByteEnQ;', "assign MWStrb   = '1;", ('SVA_MEMORY', 'mem_scoreboard') + SOCF, 'mem_top soc'),
 ('uc_done_stall', UCP, None, 'if (!StallW)', "if (1'b1)", ('SVA_MEMORY',) + SOCF, 'mem_top soc'),
 ('uc_err_drop', MEMS, None, '(UcDone && UcErr) ||', '', SOCF, 'soc'),
 ('clint_ge',  CLINT, None, 'MTimerIrq = (TimeCnt >= TimeCmp);', 'MTimerIrq = (TimeCnt > TimeCmp);', ('clint_scoreboard', 'SVA_CLINT'), 'clint_top'),
 ('clint_div', CLINT, None, "Tick    = (DivCnt == DIV_W'(TIMEBASE_DIV - 1));", "Tick    = 1'b1;", ('clint_scoreboard', 'SVA_CLINT'), 'clint_top'),
 ('plic_thr',  PLIC, None, '&& Prio[id] > Threshold[c])', '&& Prio[id] >= Threshold[c])', ('plic_scoreboard', 'SVA_PLIC'), 'plic_top'),
 ('plic_claim', PLIC, None, '& ~InFlight)) & ~ClaimMask;', '& ~InFlight));', ('plic_scoreboard', 'SVA_PLIC'), 'plic_top'),
 ('plic_cmpl_en', PLIC, None, "CompleteData == 32'(id) && Enable[c][id])", "CompleteData == 32'(id))", ('plic_scoreboard', 'SVA_PLIC'), 'plic_top'),
 ('uart_iir',  UART, None, "ClrThre  = RdAccess && (RegSel == 3'd2) && !RxIntr && ThreIntr;", "ClrThre  = 1'b0;", ('uart_scoreboard', 'SVA_UART'), 'uart_top'),
 ('uart_dr',   UART, None, "4'b0000, Dr};", "4'b0000, 1'b1};", ('uart_scoreboard', 'SVA_UART') + SOCF, 'uart_top soc'),
 ('apb_penable', BRG, None, 'assign PEnable = (State == BrAccess);', 'assign PEnable = (State == BrSetup) || (State == BrAccess);', ('SVA_APB',), 'bus_top'),
 ('apb_hi_first', BRG, None, 'Half      <= !AccUseLo;', 'Half      <= !AccUseLo || AccUseHi;', BUSF, 'bus_top'),
 ('dec_uart',  DEC,  None, "(Addr < ADDR_WIDTH'(SOC_IO_LIMIT))", "(Addr < ADDR_WIDTH'(SOC_UART_BASE))", BUSF + SOCF, 'bus_top soc'),
 ('rom_slli',  ROM,  None, "32'h01f29293;", "32'h01e29293;", SOCF, 'soc'),
 ('stip_gt',   CSRF, None, 'StimecmpHit = (MTime >= Stimecmp);', 'StimecmpHit = (MTime > Stimecmp);', C + CSR_ENV + ('SVA_CSR',) + SOCF, 'csr_top soc'),
 ('stimecmp_tm', CSRF, None, '(!MenvcfgStce || !Mcounteren[`TM])) ||', '(!MenvcfgStce)) ||', C + LOCKSTEP + CSR_ENV + ('SVA_CSR',), CT),
 ('stip_wr',   CSRF, None, 'if(!MenvcfgStce)    // STIP', "if(1'b1)    // STIP", CSR_ENV + ('SVA_CSR',), 'csr_top'),
 ('fin_code',  FIN,  None, "FINISH_PASS = 16'h5555;", "FINISH_PASS = 16'h5556;", SOCF, 'soc'),
]
# "# UVM_ERROR <file>(<line>) @ <time>: <reporter> [<ID>] ..." (the file part is absent for SVAs)
ERROR_RE = re.compile(r'^# UVM_(?:ERROR|FATAL) .*?@ *\d+: \S+ \[([^\]]+)\]')
MAX_SIMS = 10                                      # owner cap: parallel vsim (14 GiB RAM, ~0.8-1 GB each)
SUBS = ('Design', 'Verification', 'Program', 'Scripts')


def tree(repo, d):
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    for sub in SUBS:
        shutil.copytree(os.path.join(repo, sub), os.path.join(d, sub), symlinks=True)
    os.symlink(os.path.join(repo, 'ThirdParty'), os.path.join(d, 'ThirdParty'))


def locate(repo, srcs, row):
    """(file lines, 1-based line) of the one place a row's `old` text occurs (the line hint breaks ties)."""
    name, f, line, old = row[:4]
    src = srcs.setdefault(f, open(os.path.join(repo, f)).read().split('\n'))
    hits = [i + 1 for i, l in enumerate(src) if old in l]
    if len(hits) > 1:
        hits = [h for h in hits if h == line]          # several matches: the line number picks one
    assert len(hits) == 1 and src[hits[0] - 1].count(old) == 1, (name, f, hits)
    return src, hits[0]


def verify(repo):
    """Every row's `old` matches exactly once in <repo>; one line per row, no trees."""
    srcs = {}
    for m in M:
        src, line = locate(repo, srcs, m)
        print('OK {:14s} {}:{}  {}'.format(m[0], m[1], line, src[line - 1].strip()[:90]))
    print('{} rows match'.format(len(M)))


def build(repo, out):
    srcs = {}
    for row in M + [('baseline', None, None, None, None, (), ())]:
        name, f, _, old, new = row[:5]
        d = os.path.join(out, name)
        if name == 'baseline':
            tree(repo, d)
            print('baseline   (unmutated)')
            continue
        src, line = locate(repo, srcs, row)
        tree(repo, d)
        mut = list(src)
        mut[line - 1] = mut[line - 1].replace(old, new)
        open(os.path.join(d, f), 'w').write('\n'.join(mut))
        diff = subprocess.run(['diff', os.path.join(repo, f), os.path.join(d, f)],
                              capture_output=True, text=True).stdout
        changed = [l for l in diff.splitlines() if l[:1] in '<>']
        assert len(changed) == 2, (name, diff)
        print('{:12s} {}:{} {}'.format(name, f, line, changed[1][2:].strip()))


def collect(d, name):
    """Copy the finished (or stopped) regression's logs to <tree>/logs and delete its Scratch."""
    part = os.path.join(d, 'logs.part')
    shutil.rmtree(part, ignore_errors=True)
    for log in glob.glob(os.path.join(d, 'Scratch', 'x*', 'run', 'logs', '*.log')):
        xdir = os.path.join(part, log.split(os.sep)[-4])        # x32 / x64
        os.makedirs(xdir, exist_ok=True)
        shutil.copy(log, xdir)
    if os.path.isdir(part):
        os.rename(part, os.path.join(d, 'logs'))
    else:
        print('{:12s} NO LOGS (regress.sh did not run)'.format(name))
    shutil.rmtree(os.path.join(d, 'Scratch'), ignore_errors=True)


def run(out, jobs='10', par='1'):
    """Baseline first and alone (union of all tops, -c, -S), then the mutants, `par` regressions at once, `jobs` sims each."""
    jobs, par = int(jobs), int(par)
    assert par * jobs <= MAX_SIMS, 'PAR*JOBS = {} > {} (owner cap on parallel vsim)'.format(par * jobs, MAX_SIMS)
    tops = ' '.join(sorted({t for m in M for t in m[6].split()}))
    todo = [('baseline', tops, True, ())] + [(m[0], m[6], 'COMPLIANCE' in m[5], m[5]) for m in M]
    known, running = None, {}                                   # running: name -> (Popen, tree, expected)
    while todo or running:
        while todo and len(running) < par and not (todo[0][0] == 'baseline' and running):
            name, t, comp, expected = todo.pop(0)
            d = os.path.join(out, name)
            if os.path.isdir(os.path.join(d, 'logs')):
                print('{:12s} skipped (logs exist)'.format(name))
                continue
            if name != 'baseline' and known is None:
                known = baseline_known(out)
            real = [x for x in t.split() if x != 'soc']
            cmd = 'source ~/.bashrc; export MTI_VCO_MODE=64; JOBS={} {}/Scripts/regress.sh -s 1234 -x "32 64" -t "{}"{}{}'.format(
                jobs * par if name == 'baseline' else jobs, d, ' '.join(real), ' -c' if comp else '', ' -S' if 'soc' in t.split() else '')
            print('{:12s} {}'.format(name, t), flush=True)
            running[name] = (subprocess.Popen(['bash', '-c', cmd], start_new_session=True), d, expected)   # a failing regression is the expected outcome
            if name == 'baseline':
                break                                           # alone: nothing else starts until it ends
        if not running:
            continue
        time.sleep(30)
        for name, (p, d, expected) in list(running.items()):
            if p.poll() is None and name != 'baseline' and caught_live(d, expected, known):
                print('{:12s} caught, regression stopped early'.format(name), flush=True)
                os.killpg(p.pid, signal.SIGTERM)
                try:
                    p.wait(timeout=60)
                except subprocess.TimeoutExpired:
                    os.killpg(p.pid, signal.SIGKILL)
                    p.wait()
            if p.poll() is not None:
                collect(d, name)
                del running[name]


def error_ids(log):
    """Counter of UVM_ERROR/UVM_FATAL IDs in one log."""
    with open(log, errors='replace') as f:
        return collections.Counter(m.group(1) for m in map(ERROR_RE.match, f) if m)


def logs_of(out, name):
    return sorted(glob.glob(os.path.join(out, name, 'logs', 'x*', '*.log')))


def baseline_known(out):
    """(logs/x32/rv32uf-p-fadd.log, COMPLIANCE) pairs that fail without any mutant."""
    base_logs = logs_of(out, 'baseline')
    if not base_logs:
        sys.exit('baseline not run: run `mk_mutants.py run {}` first'.format(out))
    return {(rel, i) for log in base_logs for i in error_ids(log)
            for rel in [os.path.relpath(log, os.path.join(out, 'baseline'))]}


def caught_live(d, expected, known):
    """True once a running regression's log holds an expected ID the baseline log does not."""
    for log in glob.glob(os.path.join(d, 'Scratch', 'x*', 'run', 'logs', '*.log')):
        rel = os.path.join('logs', log.split(os.sep)[-4], os.path.basename(log))     # same key as the copied log
        if any(i in expected and (rel, i) not in known for i in error_ids(log)):
            return True
    return False


def check(out):
    known = baseline_known(out)
    print('baseline: {} failing (log, ID) pairs ignored'.format(len(known)))
    survived = 0
    for name, _, _, _, _, expected, _ in M:
        logs = logs_of(out, name)
        if not logs:
            print('{:12s} NOT RUN'.format(name))
            survived += 1
            continue
        hits, other = collections.Counter(), collections.Counter()
        where = collections.defaultdict(list)
        for log in logs:
            tag = '{}/{}'.format(log.split(os.sep)[-2], os.path.basename(log)[:-4])     # x32/risc_top.s1234
            for i, n in error_ids(log).items():
                if (os.path.relpath(log, os.path.join(out, name)), i) in known:
                    continue
                (hits if i in expected else other)[i] += n
                if i in expected:
                    where[i].append(tag)
        survived += not hits
        print('{:12s} {:8s} expected {}'.format(name, 'CAUGHT' if hits else 'SURVIVED', '/'.join(expected)))
        for i, n in hits.items():
            print('               {:16s} {:4d}  {}'.format(i, n, ' '.join(where[i][:6]) + (' ...' if len(where[i]) > 6 else '')))
        if other:
            print('               other: ' + ', '.join('{} {}'.format(i, n) for i, n in other.items()))
    print('{} of {} mutants caught'.format(len(M) - survived, len(M)))
    return survived


def selftest():
    assert ERROR_RE.match('# UVM_ERROR /a/commit_checker.sv(175) @ 3135: reporter [COMPLIANCE] FAIL: x').group(1) == 'COMPLIANCE'
    assert ERROR_RE.match('# UVM_ERROR @ 1525: reporter [SVA_MEMORY] MEM/WB did not').group(1) == 'SVA_MEMORY'
    assert ERROR_RE.match('# UVM_FATAL /a.sv(9) @ 0: uvm_test_top.env.sb [csr_scoreboard] bad').group(1) == 'csr_scoreboard'
    assert not ERROR_RE.match('# UVM_ERROR :    1')                       # report summary line
    assert not ERROR_RE.match('# UVM_INFO /a.sv(177) @ 9: reporter [ISS_CHK] summary: 0 mismatches')


if __name__ == '__main__':
    selftest()
    if len(sys.argv) == 3 and sys.argv[1] == "verify":
        verify(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "build":
        build(*sys.argv[2:])
    elif sys.argv[1:2] == ['run'] and len(sys.argv) in (3, 4, 5):
        run(*sys.argv[2:])
    elif len(sys.argv) == 3 and sys.argv[1] == 'check':
        sys.exit(1 if check(sys.argv[2]) else 0)
    else:
        sys.exit(__doc__)
