import uvm_pkg::*;
import shared_pkg::*;

// Used by csr_file via bind in csr_top, execute_top and risc_top.
module csr_sva (
    input logic clk, rst,
    input logic Commit, TrapTaken, MretTaken, SretTaken, ToS, TrapIsSet, Retire, CounterWrite, CsrAccess, CsrWrite, mret,
    input csr_index_t CsrIndex,
    input logic [FINAL_DATA_WIDTH-1:0] PC, Address, CsrWriteData, CsrOutPC, Mtvec, Mscratch, Mepc, Mcause, Mtval, Sepc, Scause, Stval, Stvec,
    input logic [FINAL_DATA_WIDTH-1:0] ExceptionCause, InterruptCause,
    input logic InterruptPending, IrqToS, CsrIllegal,
    input logic [2:0] Mideleg,
    input logic [1:0] MStatusFS,
    input logic FpRegWrite, FsOff,
    input fflags_t FpFlags,
    input logic [FINAL_DATA_WIDTH-1:0] MipValue, MieValue,
    input logic MStatusSIE, MStatusSPIE, MStatusSPP, MStatusMIE, MStatusMPIE, MieMEIE, MieMTIE, MieMSIE,
    input priv_mode_t PrivMode, MStatusMPP,
    input logic MStatusMPRV, MStatusTW, Wfi, WfiWait, WfiStall,
    input logic [2:0] Mcounteren,
    input logic MenvcfgStce, MipStip,
    input logic [63:0] Stimecmp, MTime,
    input logic [63:0] Mcycle, Minstret,
    input logic [4:0]  Fflags,
    input logic [2:0]  Frm,
    input vm_mode_t SatpMode,
    input logic [MMU_ASID_W-1:0] SatpAsid, SfenceAsid,
    input logic [MMU_PPN_W-1:0] SatpPpn,
    input logic SfenceVma, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid,
    input logic [FINAL_DATA_WIDTH-1:0] CsrIn
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that every redirect (TrapIsSet) is accompanied by a commit.
    a_redirect_commit: assert property (TrapIsSet |-> Commit)
        else uvm_report_error("SVA_CSR", "TrapIsSet without Commit");
    // Covers a redirect that commits.
    a_redirect_commit_cover: cover property (TrapIsSet |-> Commit);
    // Checks that at most one of trap, MRET and SRET is taken per cycle.
    a_exclusive: assert property ($onehot0({TrapTaken, MretTaken, SretTaken}))
        else uvm_report_error("SVA_CSR", "trap, MRET and SRET taken in the same cycle");
    // Covers a cycle where at most one of trap, MRET and SRET is taken.
    a_exclusive_cover: cover property ($onehot0({TrapTaken, MretTaken, SretTaken}));
    // Checks that machine CSR and privilege state holds when no instruction commits.
    a_no_commit_hold: assert property (!Commit |=> $stable({MStatusMIE, MStatusMPIE, MieMEIE, MieMTIE, MieMSIE,
                                                            Mtvec, Mscratch, Mepc, Mcause, Mtval, Fflags, Frm, Minstret,
                                                            PrivMode, MStatusMPP, MStatusMPRV, MStatusTW, Mcounteren}))
        else uvm_report_error("SVA_CSR", "CSR state changed without Commit");
    // Covers a cycle without a commit followed by a stable machine CSR state.
    a_no_commit_hold_cover: cover property (!Commit |=> $stable({MStatusMIE, MStatusMPIE, MieMEIE, MieMTIE, MieMSIE,
                                                            Mtvec, Mscratch, Mepc, Mcause, Mtval, Fflags, Frm, Minstret,
                                                            PrivMode, MStatusMPP, MStatusMPRV, MStatusTW, Mcounteren}));
    // Checks that a trap taken to M mode sets mepc to the trapped PC and moves MIE to MPIE.
    a_trap_entry: assert property (TrapTaken && !ToS |=> Mepc == {$past(PC[FINAL_DATA_WIDTH-1:1]), 1'b0} &&
                                   !MStatusMIE && MStatusMPIE == $past(MStatusMIE))
        else uvm_report_error("SVA_CSR", "trap entry did not update mepc/mstatus the next cycle");
    // Covers an M-mode trap entry.
    a_trap_entry_cover: cover property (TrapTaken && !ToS |=> Mepc == {$past(PC[FINAL_DATA_WIDTH-1:1]), 1'b0} &&
                                   !MStatusMIE && MStatusMPIE == $past(MStatusMIE));
    // Checks that MRET restores MIE from MPIE and sets MPIE.
    a_mret: assert property (MretTaken |=> MStatusMIE == $past(MStatusMPIE) && MStatusMPIE)
        else uvm_report_error("SVA_CSR", "MRET did not restore mstatus the next cycle");
    // Covers an MRET that restores MIE from MPIE.
    a_mret_cover: cover property (MretTaken |=> MStatusMIE == $past(MStatusMPIE) && MStatusMPIE);
    // Checks that a committed write to mscratch is visible on the next cycle.
    a_write_next: assert property (Commit && !TrapTaken && !mret && CsrAccess && CsrWrite && CsrIndex == mscratch
                                   |=> Mscratch == $past(CsrWriteData))
        else uvm_report_error("SVA_CSR", "CSR write not visible the next cycle (mscratch)");
    // Covers a committed write to mscratch.
    a_write_next_cover: cover property (Commit && !TrapTaken && !mret && CsrAccess && CsrWrite && CsrIndex == mscratch
                                   |=> Mscratch == $past(CsrWriteData));
    // Checks that mcycle increments by one unless it is written.
    a_mcycle: assert property (!(CounterWrite && CsrIndex inside {mcycle, mcycleh}) |=> Mcycle == $past(Mcycle) + 64'd1)
        else uvm_report_error("SVA_CSR", "mcycle did not tick");
    // Covers an mcycle increment without a write.
    a_mcycle_cover: cover property (!(CounterWrite && CsrIndex inside {mcycle, mcycleh}) |=> Mcycle == $past(Mcycle) + 64'd1);
    // Checks that minstret increments by the number of retired instructions unless it is written.
    a_minstret: assert property (!(CounterWrite && CsrIndex inside {minstret, minstreth}) |=> Minstret == $past(Minstret + 64'(Retire)))
        else uvm_report_error("SVA_CSR", "minstret did not follow Retire");
    // Covers a minstret update without a write.
    a_minstret_cover: cover property (!(CounterWrite && CsrIndex inside {minstret, minstreth}) |=> Minstret == $past(Minstret + 64'(Retire)));
    // Checks that a redirect target is halfword aligned, since mepc and sepc guarantee only bit 0.
    a_target_aligned: assert property (TrapIsSet |-> CsrOutPC[0] == 1'b0)
        else uvm_report_error("SVA_CSR", "redirect target is not halfword aligned");
    // Covers a redirect with a halfword-aligned target.
    a_target_aligned_cover: cover property (TrapIsSet |-> CsrOutPC[0] == 1'b0);
    // Checks that a trap redirect target is 4-byte aligned.
    a_trap_vector_aligned: assert property (TrapTaken |-> CsrOutPC[1:0] == 2'b00)
        else uvm_report_error("SVA_CSR", "trap vector is not 4-byte aligned");
    // Covers a trap redirect to a 4-byte aligned target.
    a_trap_vector_aligned_cover: cover property (TrapTaken |-> CsrOutPC[1:0] == 2'b00);
    // Covers a redirect whose target has bit 1 set.
    c_redirect_halfword: cover property (TrapIsSet && CsrOutPC[1]);
    // Checks that TrapIsSet, TrapTaken, PrivMode and WfiStall are never X or Z.
    a_known: assert property (!$isunknown({TrapIsSet, TrapTaken, PrivMode, WfiStall}))
        else uvm_report_error("SVA_CSR", "X on TrapIsSet/TrapTaken/PrivMode/WfiStall");
    // Covers a cycle with known trap, privilege and WFI stall signals.
    a_known_cover: cover property (!$isunknown({TrapIsSet, TrapTaken, PrivMode, WfiStall}));

    // Checks that reset clears both machine counters.
    a_counter_reset: assert property (disable iff (1'b0) rst === 1'b0 |-> Mcycle == 64'd0 && Minstret == 64'd0)
        else uvm_report_error("SVA_CSR", "mcycle or minstret is not zero in reset");
    // Covers a reset after the cycle counter has counted.
    a_counter_reset_cover: cover property (disable iff (1'b0) rst === 1'b1 && Mcycle != 64'd0 ##1 rst === 1'b0 && Mcycle == 64'd0);

    // Checks that a trap taken to M mode records the previous mode in MPP.
    a_trap_mode: assert property (TrapTaken && !ToS |=> PrivMode == MachineMode && MStatusMPP == $past(PrivMode))
        else uvm_report_error("SVA_CSR", "trap entry did not enter M with MPP = previous mode");
    // Checks that a delegated trap enters S mode with the SPP, SPIE and sepc updates.
    a_trap_mode_s: assert property (TrapTaken && ToS |=> PrivMode == SupervisorMode && !MStatusSIE &&
                                    MStatusSPIE == $past(MStatusSIE) && MStatusSPP == ($past(PrivMode) == SupervisorMode) &&
                                    Sepc == {$past(PC[FINAL_DATA_WIDTH-1:1]), 1'b0})
        else uvm_report_error("SVA_CSR", "delegated trap entry did not enter S with the SPP/SPIE/sepc update");
    // Covers a delegated trap that enters S mode.
    a_trap_mode_s_cover: cover property (TrapTaken && ToS ##1 PrivMode == SupervisorMode);
    // Checks that SRET restores the mode and mstatus fields from SPP and SPIE.
    a_sret: assert property (SretTaken |=> PrivMode == ($past(MStatusSPP) ? SupervisorMode : UserMode) && !MStatusSPP &&
                             MStatusSIE == $past(MStatusSPIE) && MStatusSPIE && !MStatusMPRV)
        else uvm_report_error("SVA_CSR", "SRET did not restore the mode / mstatus");
    // Covers an SRET that returns to U mode.
    a_sret_cover: cover property (SretTaken ##1 PrivMode == UserMode);
    // Covers a trap from U mode followed by entry to M mode.
    a_trap_mode_cover: cover property (TrapTaken && PrivMode == UserMode ##1 PrivMode == MachineMode);
    // Checks that MRET restores the mode from MPP, clears MPP, and clears MPRV unless it returns to M mode.
    a_mret_mode: assert property (MretTaken |=> PrivMode == $past(MStatusMPP) && MStatusMPP == UserMode &&
                                  ($past(MStatusMPP) == MachineMode || !MStatusMPRV))
        else uvm_report_error("SVA_CSR", "MRET did not restore the mode / clear MPP (and MPRV below M)");
    // Covers an MRET that returns to U mode.
    a_mret_mode_cover: cover property (MretTaken && MStatusMPP == UserMode ##1 PrivMode == UserMode);
    // Checks that a privilege change happens only with a trap, MRET or SRET.
    a_mode_change: assert property (PrivMode != $past(PrivMode) |-> $past(TrapTaken || MretTaken || SretTaken))
        else uvm_report_error("SVA_CSR", "privilege mode changed without a trap, MRET or SRET");
    // Covers a change of the privilege mode.
    a_mode_change_cover: cover property (PrivMode != $past(PrivMode));
    // Checks that MPP and the current mode are implemented privilege levels.
    a_mpp_legal: assert property (MStatusMPP inside {UserMode, SupervisorMode, MachineMode} && PrivMode inside {UserMode, SupervisorMode, MachineMode})
        else uvm_report_error("SVA_CSR", "MPP or the mode holds an unimplemented privilege");
    // Covers S mode with MPP holding U mode.
    a_mpp_legal_cover: cover property (MStatusMPP == UserMode && PrivMode == SupervisorMode);

    // Maps the three mideleg bits to their S-level positions in mip and mie.
    function automatic logic [FINAL_DATA_WIDTH-1:0] deleg_bits(logic [2:0] md);
        logic [FINAL_DATA_WIDTH-1:0] d = '0;
        d[9] = md[2];
        d[5] = md[1];
        d[1] = md[0];
        return d;
    endfunction
    // Returns the cause code of the highest-priority pending interrupt.
    function automatic int irq_prio(logic [FINAL_DATA_WIDTH-1:0] v);
        if(v[11])
            return 11;
        if(v[3])
            return 3;
        if(v[7])
            return 7;
        if(v[9])
            return 9;
        if(v[1])
            return 1;
        return 5;
    endfunction
    wire [FINAL_DATA_WIDTH-1:0] pend_m = MipValue & MieValue & ~deleg_bits(Mideleg) &
                                         {FINAL_DATA_WIDTH{PrivMode != MachineMode || MStatusMIE}};
    wire [FINAL_DATA_WIDTH-1:0] pend_s = MipValue & MieValue & deleg_bits(Mideleg) &
                                         {FINAL_DATA_WIDTH{PrivMode == UserMode || (PrivMode == SupervisorMode && MStatusSIE)}};
    // Checks that InterruptPending equals the presence of an enabled pending interrupt.
    a_irq: assert property (InterruptPending == (|pend_m || |pend_s))
        else uvm_report_error("SVA_CSR", "an interrupt is taken that is not pending and enabled, or one is missed");
    // Covers an enabled pending interrupt that is taken.
    a_irq_cover: cover property (InterruptPending && (|pend_m || |pend_s));
    // Checks that the taken interrupt is the highest-priority pending one for its target mode.
    a_irq_pick: assert property (InterruptPending |-> (|pend_m ? (!IrqToS && int'(InterruptCause) == irq_prio(pend_m))
                                                              : (IrqToS && int'(InterruptCause) == irq_prio(pend_s))))
        else uvm_report_error("SVA_CSR", "interrupt arbitration differs from the B4.2 rules");
    // Covers an S-level interrupt taken with no M-level interrupt pending.
    a_irq_pick_cover_s: cover property (InterruptPending && IrqToS && |pend_m == 0 && |pend_s);
    // Covers an M-level interrupt taken while an S-level interrupt is also pending.
    a_irq_pick_cover_m_first: cover property (|pend_m && |pend_s && InterruptPending && !IrqToS);
    // Checks that a delegated trap redirects to stvec, offset by the cause in vectored mode.
    a_trap_s: assert property (TrapTaken && ToS |-> CsrOutPC == ({Stvec[FINAL_DATA_WIDTH-1:2], 2'b00} +
                                                               ((InterruptPending && Stvec[0]) ? (InterruptCause << 2) : '0)))
        else uvm_report_error("SVA_CSR", "delegated trap did not redirect to stvec");
    // Checks that a delegated trap writes sepc, scause, stval, SPP and SPIE, clears SIE, and leaves M CSRs unchanged.
    a_trap_s_state: assert property (TrapTaken && ToS |=> Sepc == {$past(PC[FINAL_DATA_WIDTH-1:1]), 1'b0} &&
                                     Scause == $past(InterruptPending ? {1'b1, InterruptCause[FINAL_DATA_WIDTH-2:0]} : ExceptionCause) &&
                                     Stval == $past((InterruptPending || CsrIllegal) ? '0 : Address) &&
                                     MStatusSPP == ($past(PrivMode) == SupervisorMode) && MStatusSPIE == $past(MStatusSIE) && !MStatusSIE &&
                                     PrivMode == SupervisorMode &&
                                     $stable({Mepc, Mcause, Mtval, MStatusMIE, MStatusMPIE, MStatusMPP}))
        else uvm_report_error("SVA_CSR", "delegated trap entry wrong (sepc/scause/stval/SPP/SPIE/SIE) or changed an M CSR");
    // Covers a trap that enters S mode.
    a_trap_s_state_cover: cover property (TrapTaken && ToS ##1 PrivMode == SupervisorMode);
    // Covers a delegated interrupt that enters S mode.
    a_trap_s_cover: cover property (TrapTaken && ToS && InterruptPending ##1 PrivMode == SupervisorMode);
    // Covers a delegated exception that enters S mode.
    a_trap_s_cover_exc: cover property (TrapTaken && ToS && !InterruptPending ##1 PrivMode == SupervisorMode);

    // Checks that committing an FP register write or raised flag sets mstatus.FS to Dirty.
    a_fs_dirty: assert property (Commit && !TrapTaken && (FpRegWrite || (|FpFlags)) |=> MStatusFS == 2'b11)
        else uvm_report_error("SVA_CSR", "FPR write or raised flag did not set FS = Dirty");
    // Covers FS changing to Dirty after an FP write or raised flag.
    a_fs_dirty_cover: cover property (Commit && !TrapTaken && (FpRegWrite || (|FpFlags)) && MStatusFS != 2'b11 ##1 MStatusFS == 2'b11);
    // Checks that FS holds unless an mstatus-class write, an FP write or a raised flag occurs.
    a_fs_hold: assert property (!(Commit && CsrAccess && CsrWrite && CsrIndex inside {mstatus, sstatus, fflags, frm, fcsr}) &&
                                !(Commit && !TrapTaken && (FpRegWrite || (|FpFlags))) |=> $stable(MStatusFS))
        else uvm_report_error("SVA_CSR", "FS changed without an mstatus write, FPR write, raised flag or fcsr write");
    // Covers a retired non-CSR instruction that keeps FS = Initial.
    a_fs_hold_cover: cover property (Commit && !TrapTaken && !CsrAccess && !FpRegWrite && !(|FpFlags) && MStatusFS == 2'b01 ##1 MStatusFS == 2'b01);
    // Checks that an fcsr-space access with FS = Off raises an illegal-instruction trap.
    a_fs_off_trap: assert property (Commit && CsrAccess && CsrIndex inside {fflags, frm, fcsr} && MStatusFS == 2'b00 |-> TrapTaken && CsrIllegal)
        else uvm_report_error("SVA_CSR", "fcsr access with FS = Off did not raise illegal instruction");
    // Covers an fcsr-space access with FS = Off that traps.
    a_fs_off_trap_cover: cover property (Commit && CsrAccess && CsrIndex inside {fflags, frm, fcsr} && MStatusFS == 2'b00 && TrapTaken);
    // Checks that FsOff follows mstatus.FS being Off.
    a_fs_off_out: assert property (FsOff == (MStatusFS == 2'b00))
        else uvm_report_error("SVA_CSR", "FsOff does not follow mstatus.FS");
    // Covers FsOff matching mstatus.FS.
    a_fs_off_out_cover: cover property (FsOff == (MStatusFS == 2'b00));
    // Checks that fflags accrues the FP flags of a committed instruction without a trap or an fflags/fcsr write.
    a_fflags_accrue: assert property (Commit && !TrapTaken && (|FpFlags) && !(CsrAccess && CsrWrite && CsrIndex inside {fflags, fcsr})
                                      |=> Fflags == ($past(Fflags) | 5'($past(FpFlags))))
        else uvm_report_error("SVA_CSR", "fflags did not accrue the instruction flags");
    // Covers an fflags accrual after a committed FP instruction.
    a_fflags_accrue_cover: cover property (Commit && !TrapTaken && (|FpFlags) && !(CsrAccess && CsrWrite && CsrIndex inside {fflags, fcsr})
                                      ##1 Fflags == ($past(Fflags) | 5'($past(FpFlags))));

    // Checks that WfiStall is set exactly when WFI is waiting and no enabled interrupt is pending.
    a_wfi_stall: assert property (WfiStall == (WfiWait && !(|(MipValue & MieValue))))
        else uvm_report_error("SVA_CSR", "WfiStall is not WfiWait && no pending enabled line");
    // Covers a WFI stall that ends.
    a_wfi_stall_cover: cover property (WfiStall ##1 !WfiStall);
    // Checks that a committed WFI without a trap starts the WFI wait.
    a_wfi_wait: assert property (Commit && Wfi && !TrapTaken |=> WfiWait)
        else uvm_report_error("SVA_CSR", "retired WFI did not start the wait");
    // Covers a WFI stall that begins after a committed WFI.
    a_wfi_wait_cover: cover property (Commit && Wfi && !TrapTaken ##1 WfiStall);
    // Checks that an enabled pending interrupt ends the WFI wait.
    a_wfi_wake: assert property (WfiWait && (|(MipValue & MieValue)) && !(Commit && Wfi && !TrapTaken) |=> !WfiWait)
        else uvm_report_error("SVA_CSR", "pending enabled line did not end the WFI wait");
    // Covers a WFI wait ended by a pending enabled interrupt with MIE clear.
    a_wfi_wake_cover: cover property (WfiStall ##1 WfiWait && (|(MipValue & MieValue)) && !MStatusMIE ##1 !WfiWait);

    logic [63:0] wr64;
    logic [3:0]  wr_mode;
    logic        wr_ok, satp_wr, mode_change;
    // Decodes a satp write into its MODE, its MODE support flag, and its MODE change flag.
    always_comb
    begin
        wr64        = 64'(CsrWriteData);
        wr_mode     = (FINAL_DATA_WIDTH == 64) ? wr64[63:60] : {3'b000, wr64[31]};
        wr_ok       = (FINAL_DATA_WIDTH == 64) ? (wr_mode inside {4'd0, 4'd8, 4'd9, 4'd10}) : 1'b1;
        satp_wr     = Commit && !TrapTaken && !mret && CsrAccess && CsrWrite && CsrIndex == satp;
        mode_change = satp_wr && wr_ok && (wr_mode != 4'(SatpMode));
    end
    // Checks that satp holds when no satp write commits.
    a_satp_hold: assert property (!satp_wr |=> $stable({SatpMode, SatpAsid, SatpPpn}))
        else uvm_report_error("SVA_CSR", "satp changed without a committed write");
    // Covers a cycle without a satp write where satp holds.
    a_satp_hold_cover: cover property (!satp_wr |=> $stable({SatpMode, SatpAsid, SatpPpn}));
    // Checks that a satp write with an unsupported MODE leaves satp unchanged.
    a_satp_warl: assert property (satp_wr && !wr_ok |=> $stable({SatpMode, SatpAsid, SatpPpn}))
        else uvm_report_error("SVA_CSR", "satp write with an unsupported MODE changed a field");
    // Covers a satp write with an unsupported MODE.
    a_satp_warl_cover: cover property (satp_wr && !wr_ok);
    // Checks that a satp write with a supported MODE updates MODE, ASID and PPN.
    a_satp_write: assert property (satp_wr && wr_ok |=> 4'(SatpMode) == $past(wr_mode) &&
                                   SatpAsid == $past((FINAL_DATA_WIDTH == 64) ? wr64[59:44] : wr64[30:22]) &&
                                   SatpPpn == $past(wr64[MMU_PPN_W-1:0]))
        else uvm_report_error("SVA_CSR", "satp write with a supported MODE did not update MODE/ASID/PPN");
    // Covers a satp write with a supported MODE.
    a_satp_write_cover: cover property (satp_wr && wr_ok);
    // Checks that TLBFlush is set exactly on a committed SFENCE.VMA or a satp MODE change.
    a_flush: assert property (TLBFlush == (Commit && !TrapTaken && (SfenceVma || mode_change)))
        else uvm_report_error("SVA_CSR", "TLBFlush is not (committed SFENCE.VMA or satp MODE change)");
    // Covers a TLB flush caused by SFENCE.VMA.
    a_flush_cover: cover property (TLBFlush && SfenceVma);
    // Covers a TLB flush caused by a satp MODE change.
    a_flush_mode_cover: cover property (TLBFlush && !SfenceVma);
    // Covers a satp write with the same MODE that does not flush the TLB.
    a_no_flush_same_mode_cover: cover property (satp_wr && wr_ok && !mode_change && !TLBFlush);
    // Checks that TLBFlushAny flags reflect the zero-VA and zero-ASID operands of SFENCE.VMA.
    a_flush_any: assert property (TLBFlushAnyVA == (!SfenceVma || CsrIn == '0) &&
                                  TLBFlushAnyAsid == (!SfenceVma || SfenceAsid == '0))
        else uvm_report_error("SVA_CSR", "TLBFlushAny* is not (!SFENCE.VMA || rs value == 0)");
    // Covers an SFENCE.VMA with neither any-VA nor any-ASID flush set.
    a_flush_any_cover: cover property (SfenceVma && !TLBFlushAnyVA && !TLBFlushAnyAsid);
    // Checks that mip.STIP equals the timer compare while menvcfg.STCE is set.
    a_stip_compare: assert property (MenvcfgStce |-> MipValue[5] == (MTime >= Stimecmp))
        else uvm_report_error("SVA_CSR", "mip.STIP is not (time >= stimecmp) while STCE = 1");
    // Covers a cycle with STCE set and STIP asserted.
    a_stip_compare_cover: cover property (MenvcfgStce && MipValue[5]);
    // Covers a cycle with STCE set and STIP clear.
    a_stip_compare_low_cover: cover property (MenvcfgStce && !MipValue[5]);
    // Checks that the software mip.STIP bit follows the timer compare while STCE is set.
    a_stip_sw_hold: assert property (MenvcfgStce |=> MipStip == $past(MTime >= Stimecmp))
        else uvm_report_error("SVA_CSR", "software mip.STIP does not follow the compare while STCE = 1");
    // Covers a software write to mip while STCE is set.
    a_stip_sw_hold_cover: cover property (MenvcfgStce && Commit && CsrAccess && CsrWrite && CsrIndex == mip);
    // Checks that an S-mode stimecmp access without STCE, or with mcounteren.TM clear, traps as illegal.
    a_stimecmp_s: assert property (CsrAccess && CsrIndex inside {stimecmp, stimecmph} && PrivMode == SupervisorMode &&
                                   (!MenvcfgStce || !Mcounteren[1]) |-> CsrIllegal)
        else uvm_report_error("SVA_CSR", "stimecmp in S without STCE and mcounteren.TM did not trap");
    // Covers an S-mode stimecmp access with STCE clear.
    a_stimecmp_s_cover: cover property (CsrAccess && CsrIndex == stimecmp && PrivMode == SupervisorMode && !MenvcfgStce);
    // Checks that an M-mode stimecmp access does not trap.
    a_stimecmp_m: assert property (CsrAccess && CsrIndex == stimecmp && PrivMode == MachineMode |-> !CsrIllegal)
        else uvm_report_error("SVA_CSR", "stimecmp in M trapped");
    // Covers an M-mode stimecmp access.
    a_stimecmp_m_cover: cover property (CsrAccess && CsrIndex == stimecmp && PrivMode == MachineMode);
endmodule
