# Functional Coverage — Peripheral Verification Environments

The feature list that these covergroups close is in [VPLAN.md](VPLAN.md).

Structural functional-coverage model for every peripheral UVM environment. Each
covergroup lives in `<env>/<env>_subscriber_pkg.sv`, is fed by the monitor's
analysis port, and uses explicit bins, crosses and `ignore_bins`/`illegal_bins`
so that every defined bin is reachable (constrained-out encodings are excluded
with a rationale, never left dangling).

## How to run

From `Scratch`:

```
vsim -c    -do "do ../do/sim_<env>.do; quit -f"     # csr decode execute fetch hazard mem writeback
vsim -64 -c -do "do ../do/sim_fpu.do; quit -f"      # FPU
```

Each `sim_<env>.do` runs the test, then `coverage save <env>.ucdb` and
`coverage report -detail -output <env>_cov.txt`. Reset polarity is active-low
(`rst==1` = normal), so coverpoints sample `iff(sub_item.rst)` (CSR already did;
the others were corrected from `iff(!rst)`, which had been sampling only reset).

> Reporting note: the design compiles every subscriber package, so the Questa
> "Total coverage (filtered view)" line aggregates **all** covergroup *types*
> (and type coverage persists in the shared work library across runs). The
> authoritative per-env number is that env's own covergroup TYPE line in
> `<env>_cov.txt`: `TYPE /<env>_subscriber_pkg/<env>_subscriber/cvr_grp`.

## Coverage collected

Bins hit in the merged database of the full regression (three seeds, compliance programs, SoC programs). Every run also
ends with 0 scoreboard mismatches and 0 assertion failures.

| Block | Bench | XLEN 32 | XLEN 64 |
|---|---|---:|---:|
| `axi_interconnect` | `bus_top` | 360/360 | 385/385 |
| `c_expander` | `rvc_top` | 234/234 | 237/237 |
| `clint` | `clint_top` | 127/127 | 127/127 |
| `csr_file` | `csr_top` | 1034/1034 | 1070/1070 |
| `decode_stage` | `decode_top` | 499/499 | 504/504 |
| `execute_stage` | `execute_top` | 982/982 | 1141/1141 |
| `fetch_stage` | `fetch_top` | 154/154 | 182/182 |
| `hazard_unit` | `hazard_top` | 139/139 | 139/139 |
| `memory_stage` | `mem_top` | 592/592 | 771/771 |
| `plic` | `plic_top` | 138/138 | 138/138 |
| `pmp` | `pmp_top` | 1820/1820 | 1820/1820 |
| `ptw` | `ptw_top` | 71/71 | 229/229 |
| `rcc` | `rcc_top` | 2/2 | 2/2 |
| `risc_fpu` | `flp_top` | 1136/1136 | 1261/1261 |
| `riscv_processor` | `risc_top`, `soc_top` | 187/187 | 187/187 |
| `riscv_soc` | `soc_top` | 283/283 | 283/283 |
| `tlb` | `tlb_top` | 194/194 | 250/250 |
| `uart_16550` | `uart_top` | 206/206 | 206/206 |
| `wb_stage` | `writeback_top` | 28/28 | 28/28 |

RTL bugs found by the environments and fixed on 2026-10-23:

- **D32** `risc_fpu.sv`: `done`/`Result` cleared the cycle after completion, so
  a cache freeze in the `done` cycle made the FPU re-accept and re-run the held
  instruction with that cycle's operands. Fix: new input `hold` (= `StallE`
  from `execute_stage`, tied to 0 in `flp_top`); `done`/`Result` stay until
  the consumer advances. The FPU monitor now counts one completion per rising
  edge of `done`. Execute env 40 -> 0 mismatches; a probe saw 128
  done-during-freeze cycles and 0 re-accepts.
- **D33** `flp_add_sub.sv` `AlignWithShiftGRS`: at an exponent difference of
  exactly `FRAC_BITS+2` the hidden bit belongs in the round bit but was folded
  into sticky; an effective subtraction from a power of two (one-bit left
  renormalisation) then rounded wrong (`0x34690a4c + 0xc0800000` RNE gave
  `0xc0800000`, correct `0xc07fffff`). Fix: the in-range alignment branch now
  covers `FRAC_BITS+2`. The FPU sequence injects binade-edge pairs (5%); on the
  pre-fix RTL the env now reports 28 mismatches (was 1), a 20k-vector directed
  run 117.

### CSR RTL fix
`Design/Core/Csr/csr_file.sv` `UpdateCsr` took the CSR index as `[ADDR_WIDTH-1:0]`
(10 bits) while the read path used the full 12-bit `CsrIndex`. High CSR
addresses (`mhartid`, `mcycle`, `mvendorid`, `misa`) were truncated on write, so
those registers never updated and reads returned stale data — 100 scoreboard
mismatches. Fixed by widening the parameter to `csr_index_t`.

---

## Per-environment bin model

### CSR (`csr_subscriber_pkg.sv`) — 100%
- F-state additions (FpOp port removed; `FpRegWrite` and `fflags_t FpFlags` inputs, `FsOff` output): `FpRegWrite_cg` {no, yes}, `FpFlags_cg` (none, each of nx / uf / of / dz / nv alone, multi) and `FsOff_cg` {fs_on, fs_off} in the subscriber. Predictor groups (explicit bins): `fflags_cg` (flags raised x fflags grew / unchanged x trap; ignore_bins: no flags cannot grow, a trap accrues nothing) covers fflags accrual (Unpriv §20.2, OR of a flag already set changes nothing); `fs_dirty_cg` (FS before -> after in {off, initial, clean -> dirty, dirty stays, off / initial / clean stay} x cause {none, FPR write, flags only, both} x trap; ignore_bins: Dirty needs a cause and no trap, staying below Dirty needs no cause or a trap) covers the FS Clean -> Dirty transition (and Off / Initial -> Dirty, Priv §3.1.6.7); `fs_cg` is now state x fcsr access x trap (FS Off traps only the fcsr CSRs here). SVA: `a_fs_dirty`, `a_fs_hold`, `a_fs_off_trap`, `a_fs_off_out`, `a_fflags_accrue` with covers. Stimulus: an FP instruction (FPR write and / or flags, 6 % each) is exclusive with the other instruction classes but may trap.
- MMU additions: `SatpMode_cg` (bare, sv32 @32, sv39/48/57 @64), `SatpAsid_cg` (zero/ones/other), `TLBFlushAnyVA_cg`, `TLBFlushAnyAsid_cg`, `Flush_x_Any_cx`; SUM/MXR `yes` bins now at both XLEN. Predictor: `satp_cg` (MODE written 0, 1 / 8, 9, 10, unsupported 1..7 and 11..15 each x flush; ASID class x supported), `flush_cg` (SFENCE / MODE change x AnyVA x AnyAsid), `medeleg_cg` (bits 12, 13, 15), `mmu_cg` TVM set at both XLEN.
- Sstc additions: `CsrIndex_cg` s_idx gains stimecmp, stimecmph (x six operations). Predictor groups (explicit bins): `sstc_access_cg` (mode u/s/m x menvcfg.STCE off/on x mcounteren.TM off/on x trap/ok on a stimecmp access; ignore_bins: M never traps, U never legal, S legal only with STCE = 1 and TM = 1, so 12 reachable bins), `sstc_stip_cg` (STIP source software/compare x low/high), `sstc_mipw_cg` (committed mip write: STCE x STIP bit written, proves a write under STCE = 1 is ignored), `sstc_time_cg` (time against stimecmp: high word below, equal with low below / equal / above, high word above). Stimulus: `MTime` and the stimecmp write value draw common edge values (0, 1, 2^32-1, 2^32, all ones) so the equal cases occur.
- Sdtrig additions: `CsrIndex_cg` trig_idx gains tselect, tdata1, tdata2, tdata3, tinfo (x six operations in `CsrOp_x_CsrIndex_cx`). The core implements Sdtrig with zero triggers, so each reads 0 and ignores writes; the bins prove every operation reaches each trigger CSR without trapping in M mode. Stimulus: each has weight 1 in `CsrSelection`, like the ID CSRs.
- `rst_cg`: idle{0}, operating{1}
- `CsrAccess_cg` *(iff rst)*: no_access{0}, access{1}
- `CsrOperation_cg` *(iff rst && CsrAccess)*: csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci; `ignore_bins` system (never under access)
- `CsrIndex_cg` *(iff rst && CsrAccess)*: fflags, frm, fcsr, mstatus, medeleg, mideleg, mie, mtvec, mscratch, mepc, mcause, mbadaddr, mcycle, mhartid; `ignore_bins` misa/mvendorid/mip (read-only under access)
- `Traps_cg`: all 13 trap causes
- `mret_cg`, `TimerInterrupt_cg`, `ExternalInterrupt_cg`, `SoftwareInterrupt_cg`, `TrapIsSet_cg`: {0},{1}
- `RoundingMode_cg`: RNE, RTZ, RDN, RUP, RMM, DYN
- Crosses: `CsrOperation × CsrIndex`; `Traps × mret` (`ignore_bins` trap-with-mret); `{Timer,External,Software}Interrupt × TrapIsSet`

### Decode (`decode_subscriber_pkg.sv`) — 100%
- F-extension additions (`Frm`, `FsOff` inputs; `Rs1FD/Rs2FD/Rs3FD`, `Rs3FE`, `RD3FE`, `FpReadsD`, `FpLoadE`, `FpStoreE` outputs): `opcode_cg` gains load_fp (FLW), store_fp (FSW), fmadd, fmsub, fnmsub, fnmadd; `FPUControlE_cg` gains the four FMA ops and `op64` (FCVT.L/LU.S, FCVT.S.L/LU, RV64 only); `FpLoadE_cg`, `FpStoreE_cg`, `FpReadsD_cg` {0}/{1}; `Rs3FD_cg` (all FPRs); `FpMemWidth_cg` {W, other} for FLW / FSW (FLW / FSW coverage).
- FS Off traps: `FsOff_cg` {fs_on, fs_off} x `FpClass_cg` {other, flw, fsw, op_fp, fma} for an instruction that latches into ID/EX = `FsOff_x_FpClass_cx` (every F opcode class is flagged illegal under FS Off, checked by the predictor).
- Reserved rm traps: `RmClass_cg` {static_ok, static_reserved (101/110), dyn_ok, dyn_reserved (111 under frm 101-111)} (ignore_bins: no rm field) x `FpClass_cg` {op_fp, fma} = `RmClass_x_FpClass_cx` (ignore_bins: FLW, FSW, other have no rm). Stimulus: `Frm` 60 % legal / 40 % reserved, `FsOff` 15 %, FMA fmt = S 75 %.
- `opcode_cg`: every claimed opcode space incl. AMO, plus other (illegal)
- `AmoOpE_cg`: all eleven decoded LR/SC/AMO* operations (legal AMO only)
- `ALUControlE_cg`: 18 ALU ops; `FPUControlE_cg`: 21 FPU ops
- `CsrOperationE_cg` (7), `CsrIndexE_cg` (17), `SelectorE_cg` (4), `MoveOperationE_cg`/`MoveOperationW_cg` (3), `RoundModeE_cg` (6), `funct3E_cg` (0-7)
- Control flags {0}/{1}: RegWriteE, FPURegWriteE, MemWriteE, BranchE, JumpE, ALUSrcE, CsrAccessE, EcallE, EbreakE, MRetE, FlushE, FPUValidE, RegWriteW, FPURegWriteW
- `IllegaleInstructionE_cg`: lo{0}; `ignore_bins` high (ValidInstructions generates only legal opcodes)
- `Rs1D_cg`, `Rs2D_cg` (all GPRs); `RdW_cg` (`ignore_bins` zero)
- Cross: `opcode × SelectorE`. (FP control×round and move×fpu-write crosses intentionally omitted — combinations are decoder-determined; covered by individual coverpoints and the FPU env.)

### Execute (`execute_subscriber_pkg.sv`) — 100%
- F-integration additions (`RD3FE`, `ForwardFloatingCE`, `FpLoadE`, `FpStoreE` inputs; `FpFlagsM`, `FpLoadM`, `FsOff`, `Frm` outputs; `OverflowM`..`InvalidDivM` removed): `FPUControlE_cg` gains the four FMA ops and `op64` (FCVT.L/LU forms, RV64 only); `ForwardFloatingCE_cg` {0, 1, 2}; `FmaOp_cg` {fmadd, fmsub, fnmsub, fnmadd}; `FmaOp_x_ForwardC_cx` = every FMA x the source of rs3 (register file, WB, MEM).
- FLW / FSW: `FpLoadE_cg`, `FpStoreE_cg`, `FpLoadM_cg` {0}/{1}; `FpStore_x_ForwardB_cx` (FSW data from the FPR file, WB or MEM, ignore_bins: not a store).
- fflags / FS: `FpFlagsM_cg` (none, nx, uf, of, dz, nv, multi); `FsOff_cg` {fs_on, fs_off}; `FpCsrAccess_cg` {fflags, frm, fcsr} and `FsOff_x_FpCsr_cx` (fcsr accesses while FS is Off trap); `Frm_cg` legal[] 0..4. The Csr constraint now writes `frm` only with `csrrwi` of 0..4 and `fcsr` only with the immediate forms, so frm stays legal and `Frm` is exercised; no legal FP, FLW or FSW is drawn while FS is Off (decode flags them illegal).
- MMU additions: `SatpMode_cg`, `SatpAsid_cg`, `TLBFlushAnyVA_cg`, `TLBFlushAnyAsid_cg`, `Flush_x_Any_cx`; SUM/MXR `hi` at both XLEN.
- `ALUControlE_cg` (18), `funct3E_cg` (0-7), `CsrOperationE_cg` (7), `CsrIndexE_cg` (17), `SelectorE_cg`/`SelectorM_cg` (4), `FPUControlE_cg` (21), `RoundModeE_cg` (6), `MoveOperationE_cg` (3)
- `ForwardAE_cg`/`ForwardBE_cg`: {0,1,2,3,4}; `ForwardFloatingAE_cg`/`BE`: {0,1,2}
- Control flags {0}/{1}: BranchE, JumpE, RegWriteE, FPURegWriteE, CsrAccessE, ALUSrcE, MemWriteE, MRetE, EcallE, EbreakE, IllegaleInstructionE, Timer/Software/ExternalInterrupt, FPUValidE, PCSrcE, RegWriteM, MemWriteM, TrapIsSet
- `Rs1E_cg` (all GPRs); `RdE_cg` (`ignore_bins` zero)
- Data sign bins {neg,pos}: RD1E, RD2E, SignImmE, ALUOutM, WriteDataM
- Crosses: `ALUControl × funct3`; `funct3 × Branch`; `ForwardAE × ForwardBE`; `RegWriteE × FPURegWriteE` (`ignore_bins` both-low/both-high — `CantEqualize`)

### Hazard (`hazard_subscriber_pkg.sv`) — 100%
- FMA rs3 forwarding: `ForwardFloatingCE_cg` none{0}, wb{1}, mem{2}; `ForwardC_x_FPURegWrite_cx` (select x FPURegWriteM x FPURegWriteW, M over W for Rs3FE).
- FpLoadStall: `FpLoadE_cg`, `FpReadsD_cg` {0}/{1}; `FpLoadSrc_cg` (which decode source names the FLW destination: none, rs1, rs2, rs3, multi; f0 is a real register); `FpLoadStall_cx` = FpLoadE x FpReadsD x source. Predictor: LWStall = integer load-use rule || FpLoadStall (FLW also triggers the integer rule through its rd, a one-cycle bubble accepted as-is). SVA `a_fp_load_stall` (+ cover).
- `ForwardAE_cg`/`ForwardBE_cg`: none{0}, wb{1}, mem{2} (FP->integer results ride `ALUOutM`, no FPU forward source)
- `ForwardFloatingAE_cg`/`BE`: none{0}, wb{1}, mem{2}
- Stall/flush outputs {0}/{1}: StallF, StallD, StallE, StallM, StallW, FlushD, FlushE, FlushM
- Control inputs {0}/{1}: RegWriteM, RegWriteW, FPURegWriteM, FPURegWriteW, PCSrcE, TrapIsSet, FPUValidE, FPUDoneE, ICacheHit, DCacheHit
- `SelectorE_cg` (4)
- Crosses: `RegWriteM × RegWriteW`; `FPUValidE × FPUDoneE × DCacheHit`; `ForwardAE × ForwardBE`; `StallD × StallE` (`ignore_bins` StallE without StallD); `FlushM × StallM` (`ignore_bins` flush while frozen)
- Stimulus raises a redirect only when EX advances (contract); x0 stays in the register pools so the x0 guards are exercised.
- Directed sequence `hazard_directed_seq` biases registers into a shared set to exercise all forward sources.

### TLB (`tlb_subscriber_pkg.sv`) — 100% at XLEN 32 and 64
- Outcome and maintenance: `Hit_cg`, `PageFault_cg` (on hits), `Reset_cg`, `Flush_cg` (`FlushEn`), `Refill_cg`, `RefillLevel_cg` (0..max), `RefillG_cg`; cross `Flush x Refill` (flush wins over a coincident refill)
- Access context on hits: `Mode_cg`, `Sum_cg`, `Mxr_cg`, `Type_cg`; hit entry: `HitIdx_cg` (0..7), `HitLevel_cg`, `R/W/X/U/A/D_cg`
- Levels per XLEN by construction: 0..1 at RV32 (4 KiB, 4 MiB), 0..4 at RV64 (`TLB_MAX_LEVEL`); no ignore bins for this
- ASID / G: `VpnClass_cg` {G entry, ASID match, ASID mismatch} of the lowest valid entry whose VPN matches, crossed with `VpnLevel_cg` (`Level_x_Class_cx`)
- Flush: `FlushCase_cg` {all, ASID, VA, VA+ASID} crossed with four flags (G hit, G kept, non-G hit, non-G kept). `ignore_bins` only for what Priv §12.2.1 forbids: an ASID flush never removes a G entry; an all-flush removes every entry (so none is kept)
- `VaFault_cg`: {SatpMode, VAFault} pairs per XLEN (array bins): RV32 {Bare,Sv32} x 0; RV64 Bare x 0 and Sv39/48/57 x {0,1}
- Crosses: `HitIdx x Level`, `Level x Type`, `Level x Class`, `Mode x Sum x U x Type`, `Type x Mxr x R x W x X`, `Type x A x D`, `PageFault x Type`
- Predictor (`tlb_predictor_pkg.sv`): entry array and round-robin pointer written from the spec; exact hit/miss/PA/fault/VAFault, except where two valid entries match one address (any matching result accepted).
- Sequences: `tlb_seq` (pool-based random, overlapping pages on purpose) and `tlb_fill_seq` (full flush, 2..12 refills with distinct top VPN chunk, lookups of the refilled pages, mostly with the entry's ASID).
- SVA: existing plus `a_vafault_mode`, `a_flush_wins`, each with a cover.

### CLINT (`clint_subscriber_pkg.sv`)

- `Reg_cg` x `Dir_cg` (an access = rst, PSel, PEnable high): msip, mtimecmp lo/hi, mtime lo/hi, and three gap bins (above msip, between mtimecmp and mtime, top of the page) read and written; unaligned offsets are `ignore_bins` (the item constraint `Aligned`, the bridge issues word offsets).
- `RegStrb_cx`: write strobes {none, each single byte, full, mixed} on each of the five registers (the gaps are `ignore_bins`: a strobe pattern there is not observable).
- `CmpHiData_cg` / `CmpLoData_cg`: full-strobe write data {0, all ones, other}: the all-ones sentinel of the safe 64-bit mtimecmp update.
- `MTimerIrq_cg`, `MSoftIrq_cg` levels; `TimerEdge_cg`, `SoftEdge_cg` rise and fall; `Wrap_cg` the carry from mtime lo into hi; `TimeHi_cg` {0, all ones, other}; `Phase_cg` {idle, setup, access} (PEnable without PSel is never driven: `ignore_bins`); `Rst_cg` both levels.
- Predictor: ACLINT MSWI + MTIMER from the spec, one expected item per clock (MTime, MTimerIrq, MSoftIrq, PReady, PSlvErr, PRData of a read access). SVA: `a_irq`, `a_div`, byte-strobe take/keep, hold, unmapped, each with a cover. RAL: mtime excluded from bit-bash and reset compare.

### PLIC (`plic_subscriber_pkg.sv`, `plic_predictor_pkg.sv`)
- Subscriber `cvr_grp` (stimulus): `Reg_cg` every register of the map, read and write, both contexts, plus the gaps (`unmapped_rd/wr`) and the read-only pending write; `PrioSrc_cg` first / inner / last source (address decode ends); `PrioVal_cg`, `ThrVal_cg` all 8 values (0 = never, 7 = max); `Strb_cg` none / partial / full; `CompleteId_cg` 0 / valid / top; `Lines_cg` none / one / many; `Phase_cg` idle / setup / access; `Rst_cg`. `line_cg`: one bin per source line (31). No ignore bins.
- Predictor groups (outcomes the model decided, so the stimulus cannot show them): `model_cg` = claim none / id / tie won by lowest ID / returned although EIP low (threshold) / 0 although a priority-0 source is pending / 0 although a source is pending but not enabled, and complete released / no-op (not in flight) / ignored (not enabled) / ignored (ID 0), each x context M, S. `gw_cg` = line held back by in flight, set, re-pend after complete. `eip_cg` = none / M only / S only / both.
- RAL: `uvm_reg_hw_reset_seq` before the main sequence; after a DUT and model reset `uvm_reg_bit_bash_seq` and `uvm_reg_access_seq` (frontdoor + backdoor). Pending and claim/complete are excluded from bit-bash and reset compare, and from the access sequence too (no storage to peek for claim).
- SVA (`plic_sva.sv`): `a_eip_m/s`, `a_claim_value`, `a_claim_clears`, `a_claim_idle`, `a_setup_no_effect`, `a_inflight_blocks`, `a_gateway`, `a_complete_clears`, `a_complete_ignored`, each with a cover.

### PMP (`pmp_subscriber_pkg.sv`)

- Full matches cross privilege (U/S/M), access type, TOR/NA4/NAPOT, lock bit and all 16 winning indices. No-match cases cross privilege with access type.
- RV64 also crosses partial matches with load/store, TOR/NA4, privilege, lock and winning index. Only naturally aligned 8-byte data accesses span two PMP granules, and every NAPOT region is aligned to at least 8 bytes.
- Range bins sample equal and reversed TOR bounds and an all-memory NAPOT entry. The scoreboard compares every access against the ISS byte-range model.

### PTW (`ptw_subscriber_pkg.sv`) — 100%
- `Side_cg` {instr, data}; `Kind_cg` {refill, page fault, access fault}; `Mode_cg` per XLEN (Sv32 on RV32; Sv39/48/57 on RV64); `Asid_cg` {0, low, high}; `Level_cg` refill level per XLEN
- `Case_cg`: {mode, outcome, level, side} built by a `with` clause per XLEN: refill at every level, V=0, R0W1, non-leaf D/A/U, PTE-read access fault at each level, pointer at level 0, misaligned superpage at levels 1+, N / PBMT / reserved bits (RV64 only)
- `Prio_cg`: single I, single D, D wins with both requesting, I served second; `Lat_cg` 0-3; `Hold_cg` 0-3 (faults)
- Stimulus changes satp (mode, PPN, ASID) after a single walk has started; SVA `a_refill_asid` and `a_level_down`
- No Svade/permission/PPN-range bins: those are TLB/PMP rules

### Memory (`mem_subscriber_pkg.sv`) — 100%
- FLW (`FpLoadM` input; `OverflowM`..`InvalidDivW` removed): `FpLoadM_cg` {0}/{1}, `FpLoadM_x_CacheHit_cx` (hit and refill), `FpLoadM_x_Trap_cx` (a trapping load's FPR result is undefined and not compared). Predictor: FPUOutW = low word of the loaded value for an FLW (Unpriv §20.5), else FPUOutM; `chk_fpuout` drops the compare only when the FLW load itself is undefined. SVA `a_flw_word` (+ cover). Stimulus: FLW = valid word load writing an FPR, 10 %.
- `LoadSize_cg`: lb, lh, lw, lbu, lhu (+ lwu, ld at XLEN 64); `StoreSize_cg`: sb, sh, sw (+ sd)
- `Lane_cg`: every byte lane of the access address
- Crosses: `LoadSize × Lane`, `StoreSize × Lane` (every lane for every size: misaligned loads and stores do not trap); `MemWriteM × CacheHitM`; `MemReadM × CacheHitM`; `SelectorM × RegWriteM`
- `CacheHitM_cg`: miss{0}, hit{1}; {0}/{1}: ValidM, MemReadM, MemWriteM, StallW, RegWriteM, FPURegWriteM, RegWriteW
- `SelectorM_cg`/`SelectorW_cg` (4), `MoveOperationM_cg` (3); FP flags {0}/{1}
- `RdM_cg` (`ignore_bins` zero); data sign bins {neg,pos}: ALUOutM, ReadDataW, ALUOutW
- `AmoOp_cg`: all eleven LR/SC/AMO* operations; `AmoSize_cg`: .W (+ .D at XLEN 64)
- Translation (both XLEN; Sv32 on RV32, Sv39/48/57 on RV64): `Mode_cg` x `Priv_cg` (serviced access); `DataExc_cg` all four causes; `FlushKind_cg` {all, ASID, VA, VA+ASID}; `IWalk_cg` {none, refill, page fault, access fault}; `RefillLevel_cg` (0..1 / 0..4), `RefillG_cg`; `HitModeLevel_cg` {mode, page level} of a translated DTLB hit (only levels the mode has); `VaFault_cg` {mode, store, VAFault} (VAFault bins RV64 only); `HitClass_cg` {G page other ASID, G page same ASID, ASID match, VPN-only match under another ASID}; `PtePmp_cg` {NA4 region, R, PTE read denied} (`na4_straddle` = 8-byte PTE half inside an NA4 region, RV64 only). Bins that do not exist on a width are `with (FINAL_DATA_WIDTH ...)` or left out of the bin list.
- I/O window (`mem_top` PMA_MAP = bench map + I/O over the top 4 KiB of RAM, item kind `IoWindow`): `IoKind_cg` {load, store} x `IoSize_cg` (b, hw, w, bu, hwu; wu, d at XLEN 64) = `IoAccess_cx` (`ignore_bins` unsigned loads as stores), sampled for an access that went through the uncached port; `IoFreeze_cg` {advance, frozen}: uncached Done with / without `StallW` (the access is not reissued); `IoAmoOp_cg` {lr, sc, rmw} x `IoAmoCause_cg` {load_access, store_access} = `IoAmo_cx` (LR: cause 5; SC / AMO*: cause 7; `ignore_bins` the other pairings): AMO / LR / SC into I/O fault. The page tables sit one page below the window (a PTE read from I/O faults).
- Misaligned loads and stores (Unpriv §2.6; item knob `MisKind` {aligned, in word, word, line, page crossing}, `HiEdge`): `MisPart_cg` {low, high, store low-part write}; `MisAccess_cg` one bin per reachable {store, size, byte offset, class}: HW at an odd offset, W at offsets 1-3 (RV32) / 1-3, 5-7 (RV64), D at 1-7 (RV64), class `in word` when the access fits its word, else `word` / `line` / `page` crossing (a page crossing is the last word of a page); sampled on an advancing access with no fault. `MisFault_cg` {load, store} x {low, high part} x {page, access fault} of a crossing access (a low-part fault comes from the access address, a high-part fault only from a page crossing). `MisIo_cg` {load, store} x {in word, word, line, page}: a misaligned access to I/O is an access fault, never split. No bin is ignored. Reachability: a high-part page fault is a store or load at leaf-table page 23 (supervisor read/write, `mem_test`) into page 24 (V = 0); a high-part access fault is page 21 into page 22 (leaf beyond RAM, store and load), or, untranslated and for loads only, page 30 into the I/O page (stores never reach the pages above the data pages, so an untranslated store has no high-part fault). `HiEdge` aims the address there. SVA: `a_mis_no_early_write`, `a_mis_access_count`, `a_mis_order_*`, `a_mis_not_io*`, `a_mis_tval*` (+ covers).
- Predictor (`mem_flat_predictor_pkg.sv`): flat byte-exact memory (misaligned accesses byte-exact over two words and two pages, no store unless both parts pass, tval of the faulting part, misaligned I/O access fault, an access that crosses a word leaves MEM from its last part), ISA load/store semantics, `ReadDataW` compared for loads only, MEM/WB held while `StallW`. A extension: LR/SC reservation and AMO* read-modify-write, committed once when MEM advances; the window is still RAM, so it adds only the AMO / LR / SC-in-I/O access faults and the PTE-in-I/O access fault. `mem_top` adds a random external freeze (`ExtraStall`) so an SC / AMO* is held in MEM after its access is done.

### Bus (`bus_subscriber_pkg.sv`)

- `Region_cg` {dram, rom, finisher, clint, plic, uart, io_gap, hole}, `Rw_cg`, `Size_cg` {1, 2, 4 B; 8 B only at RV64 by a `with` clause}, `Burst_cg` {single, INCR burst, FIXED burst, WRAP burst (ROM reads)}, `Len_cg` (beats 1, 2, 3-4, 5-8, 9-16, 17-64), `Resp_cg` {OKAY, SLVERR, DECERR}, `Reset_cg`
- `Hole_cg`: the seven address ranges that no device claims: DECERR holes (below ROM, ROM to I/O window, after the I/O window, above DRAM) and SLVERR gaps inside the I/O window (finisher to CLINT, CLINT to PLIC, UART tail)
- `Split_cg` {lower word only, upper word only (RV64), both words (RV64)}: the APB transfer pattern of a single-beat device access, taken from what the monitor saw on the device ports
- `Dev_x_ByteOff_cx`: device x PADDR[1:0] (0..3) of a single-beat device read; the byte offset is forwarded because the UART selects byte registers by it
- Crosses: `Region x Rw`, `Region x Size`, `Region x Burst`, `Hole x Rw`, `Split x Rw`, `Region x Resp`. `ignore_bins` only for responses the address map rules out: DRAM is always OKAY, ROM never DECERR, devices never DECERR, an I/O gap is always SLVERR, a hole always DECERR
- Predictor (`bus_predictor_pkg.sv`): the spec address map and ROM words; DRAM and device register files as byte / word memories; checks response per beat, read data of OKAY beats, and the APB transfers (count, order, offset, data, strobes)
- Stimulus: 20000 transactions per run, each address kind also within 64 B of its window edges; AXI4-legal bursts only (aligned start, no 4 KiB crossing, FIXED up to 16 beats); the TB device models insert APB wait states and the shims 25 % AXI back-pressure
- SVA: `AXI_Assertions` on the decoder slave port and every AXI target; `APB_Assertions` on the four device ports; `bus_sva` on the bridge

### WriteBack (`writeback_subscriber_pkg.sv`) — 100%
- `SelectorW_cg` (4); `PCSrcE_cg`, `StallF_cg`, `TrapIsSet_cg`: {0}/{1}
- Data sign bins {neg,pos}: ALUOutW, ReadDataW, CsrOutW
- Crosses: `SelectorW × TrapIsSet`; `PCSrcE × StallF`

### FPU (`flp_subscriber_pkg.sv`)
- `operation_cg` (25 ops, +4 RV64-only `FCVT.L/LU.S`, `FCVT.S.L/LU` bins with `with (FINAL_DATA_WIDTH == 64)`), `round_mode_cg` (6)
- `InA_class_cg`/`InB_class_cg`/`InC_class_cg`: +0, -0, subnormal, normal, +inf, -inf, sNaN, qNaN (decoded from exponent/fraction; Unpriv 20.3, 20.6)
- Fflags `NV_cg`, `DZ_cg`, `OF_cg`, `UF_cg`, `NX_cg`: {0}/{1} each
- FMA: `fma_op_cg` {FMADD, FMSUB, FNMSUB, FNMADD}; crosses `fma_x_InA_cx`, `fma_x_InB_cx`, `fma_x_InC_cx` (every sign variant x every special class of each operand, inf*0 + qNaN included)
- Float -> integer: `fcvt_op_cg` {W, WU, L, LU}, `fcvt_bound_cg` input {+2^31, -2^31, +2^63, -2^63, +2^32, +2^64}; cross `fcvt_bound_x_op_cx` (rounding precedes the range check, so the limit hits both in-range and saturating results)
- Integer -> float: `i2f_op_cg` {W, WU, L, LU}, `int_bound_cg` {0, 1, 2^31-1, 2^31, 2^32-1, 2^32, 2^63-1, 2^63, 2^64-1}; cross `int_bound_x_op_cx`
- Tininess after rounding (Unpriv 20.5): `tiny_cg` {exact subnormal result, no UF; tiny and inexact, UF; tiny before rounding but rounds up to 2^-126, NX without UF}; `ignore_bins other` (every other result)
- Crosses: `operation x round_mode`; `InA_class x InB_class`; `op x NV/DZ/OF/UF/NX` (`op_x_*_cx`). `ignore_bins cannot` removes only a flag an op cannot raise (Unpriv F flag column): NV never from sign injection, FMV, FCLASS, integer -> float; DZ only FDIV; OF only FADD/FSUB/FMUL/FDIV/FMA; UF only FMUL/FDIV/FMA (a tiny FADD/FSUB is exact); NX never from sign injection, FMIN/FMAX, FMV, compares, FCLASS
- Stimulus kinds (`flp_item.kind`): K_RANDOM, K_SPECIAL, K_FMA_SIGN, K_FCVT_BOUND, K_TININESS
- `held_cg` {0, 1, >=2 cycles}: a finished result held by `hold` before it is taken (the unit test drives `hold` on ~30% of cycles)
- Handshake (valid/busy/done) is covered by the SVA covers `c_busy_during_op`, `c_done_low_while_busy`, `c_valid_low_between_ops`: item-level sampling sees one finished op per item and cannot hit them
- SVA (`fpu_sva.sv`): `a_fflags_hold` (Fflags stable while `hold`), `a_fflags_zero` (Fflags == 0 for FSGNJ*/FMV/FCLASS), each with a cover
- The Python golden was removed; `flp_ref_pkg` is the reference of the scoreboard; Berkeley TestFloat vectors (`flp_testfloat`) are a second, independent one. `flp_ref_selftest`, called by `flp_top` at time 0, checks `flp_ref_pkg` against hand-computed vectors.

### Fetch (`fetch_subscriber_pkg.sv`) — 100%
- `rst_cg`: active{0}, idle{1}
- {0}/{1}: StallD, FlushD, CacheHitF (pins) and StallBit, FlushBit (driver requests, sampled by the monitor); `PCF_align_cg`: word_aligned{2'b00}, halfword{2'b10} (IALIGN = 16; bit 0 is never set)
- C extension and parcel buffer: `Straddle_cx` = `Access_cg` {hit = completion at PC + 2 with the low half buffered, miss = first access after a redirect (split fill)} x `Crossing_cg` {word, line, page} (the second half starts a grain, a cache line, a page); `HitItlbMiss_cg` {walk, mapped} on a buffer-hit access; `HiFault_cg` {access, page} for a fault on the PC + 2 access (`FetchExcHiD`); `HitRedirect_cg` {redirect, none} (FlushD while the completion is pending); `Quadrant_cg` {16-bit quadrant 0, 1, 2; 32-bit}; `Illegal_cg` {16-bit illegal (expands to 0), 16-bit legal}
- Reachability: the generated program is far shorter than a page, so `fetch_code_pkg` overlays a straddling instruction on the ROM at every page boundary and at the line boundaries around the first page boundary (fetch_top patches the ROM, the memory checker applies the same overlay). `K_LINE` / `K_PAGE` targets sit just below those boundaries; sequential flow gives the buffer hits and a redirect to the straddle gives the miss. The access fault on PC + 2 comes from the top of RAM (Bare / M-mode PC = 0x1FFFE), the page fault and the ITLB walk from a page crossing in S / U mode. No bin is ignored or unreachable.
- SVA (`fetch_sva.sv`): `a_buf_sequential_hit`, `a_buf_miss_two_access`, `a_buf_cleared_on_flush`, `a_buf_no_fault_fill`, `a_compressed_step` (and `a_pc_plus4` for 32-bit), each with a `_cover`; extra covers `c_buf_hit_fault`, `c_buf_hit_itlb_miss`
- Translation: `Mode_cg` x `Priv_cg` (Bare + Sv32 / Sv39 / Sv48 / Sv57 by XLEN); `FlushKind_cg` {all, ASID, VA, VA+ASID}; `Walk_cg` {none, refill, page fault, access fault}; `RefillLevel_cg`, `RefillG_cg`; `HitModeLevel_cg` {mode, level} of a translated ITLB hit; `VaFault_cg` {mode, VAFault}; `HitClass_cg` {G other ASID, G same ASID, ASID match, ASID miss}
- Crosses: `StallD × FlushD` (`ignore_bins` flush while stalled); `CacheHitF × FlushD` (`ignore_bins` flush on a miss); `StallBit × FlushBit`
- The two ignored bins are impossible by the pipeline contract (a redirect is only raised when EX advances; a stall or miss stops EX), which `fetch_top` enforces with `FlushD = FlushBit & !StallD`.

### UART (`uart_subscriber_pkg.sv`)

Four covergroups, explicit bins, no `ignore_bins` except `Count_x_Pop_cx.empty_pop` and `Fifo_x_Held_x_Pop_cx.empty_pop` (a pop at an empty FIFO cannot happen).
- `apb_grp` (one sample per APB access cycle): `Reg_cg` x `Dir_cg` (all 8 byte registers, read and write; writes to LSR / MSR are ignored by the DUT); `Window_cg` x `Dir_cg` (offsets >= 8 read 0, writes ignored); `Strobe_cg` (none, each lane, full, several) because the byte-lane rule is the port contract; `Banked_cx` = `Dlab_cg` x `Bank_cg` {offset 0, 1} x `Dir_cg` (DLAB banking of RBR/THR/DLL and IER/DLM); `Iir_cg` {0x00, 0x01, 0x02, 0x04, 0x06, 0xC0, 0xC1, 0xC2, 0xC4, 0xC6} (ID priority and FCR FIFO-enable bits); `Lsr_cg` {0x60, 0x61}; `Msr_cg` (all 16 values of the status lines), `MsrCts_cg`, `MsrDsr_cg`, `MsrTeri_cg`, `MsrDcd_cg` (each change bit clear and set); `McrRsvd_cg` (written value of MCR 7:6), `Loop_cg`; `FcrClear_cg` x `FcrData_cg` (FIFO enable before and after, clear bit, FIFO empty or not); `RbrRead_cg` (empty, one, partly filled, full); `ThrByte_cg`, `ThrePend_cg` (THR written with THRE pending or not); `IerValue_cg` (all 16), `EtbeiEdge_cg` (the ETBEI 0 -> 1 re-arm rule); `FcrEnable_cg`.
- `rx_grp` (one sample per RX byte offered): FIFO count {empty, one, mid, nearfull, full = byte dropped} x simultaneous RBR pop.
- `path_grp` (one sample per received byte, from the line or looped back): FIFO enable, loopback, data held, simultaneous pop and clear.
- `state_grp` (every cycle): reset seen; `Irq_cg`; `Cause_cg` {none, THRE only, RX only, both}; `Ms_cg` (modem status interrupt pending).
The DUT state taps (RxCount, Dlab, ThrePending, Ier, FifoEn, Mcr, MsrDelta) come from `uart_top` and feed coverage only.

### Core commit (`commit_coverage_pkg.sv`)

Sampled by `commit_checker` from the reference model before each step, on `risc_top` and `soc_top`; both benches fill one set of bins.
- `trap_cg`: mode x exception cause x target mode. Illegal: a trap from M to S, an ECALL cause of another mode, an instruction page fault in M.
- `irq_cg`: each pending source x mode x delegation x outcome (`mie` clear, global enable clear, held in M, lost to a higher priority, taken), and for a taken interrupt mode x delegation x global enable of the target mode.
- `time_cg`: step between two reads of `time` or `timeh` (0, 1 to 15, 16 or more) and a change of the upper half.
- `Verification/Soc/tests/soc_trap_matrix.S` alone reaches every bin of `trap_cg` and `irq_cg`.
