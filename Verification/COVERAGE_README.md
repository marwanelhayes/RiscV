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
vsim -64 -c -do "do ../do/sim_fpu.do; quit -f"      # FPU needs the 64-bit DPI golden lib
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

| Environment | Functional coverage | Scoreboard | Notes |
|-------------|--------------------:|-----------:|-------|
| CSR         | subscriber **100.00%**, predictor 99.52% | 0 fail | B5.4: satp MODE/ASID/WARL, flush cause and Any* shape, RV64 SUM/MXR/TVM, medeleg 12/13/15; the predictor gap is the pre-existing `s_trap_cg` U x cause cross |
| Hazard      | **100.00%** | 0 fail | predictor from the PLAN_B §3.4 contract |
| TLB         | **100.00%** | 0 fail | 8-entry array + round-robin pointer, levels/ASID/G/selective flush/VAFault from the B5.4 card, permission rules from `vm_ref_pkg` |
| PTW         | **100.00%** | 0 fail | B5.4 Sv32/Sv39/48/57 walker; software-walk predictor on `vm_ref_pkg::pte_eval` |
| Memory      | **100.00%** | 0 fail | sub-word loads/stores from the ISA |
| WriteBack   | **100.00%** | 0 fail | |
| Execute     | 99.51% | 0 fail | B5.4: SatpMode/Asid, TLBFlushAny*, `Flush_x_Any_cx`; gaps `CsrOperationE.system`, `funct3 x Branch` unchanged |
| Decode      | 94.84% | 0 fail | FPUControlE 20/21, EcallE 1/2 (stimulus) |
| FPU         | 91.17% | 0 fail | D33 fixed 2026-10-23 |
| Fetch       | **100.00%** | 0 fail | StallBit/FlushBit now sampled (2026-10-23) |
| risc_top    | — | 0 fail | ISS lock-step: 10 seeds, traps + random interrupts |

Status as of 2026-10-23 (32-bit regression). RTL bugs found by the envs and
fixed with owner approval on 2026-10-23:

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
`Design/csr_file.sv` `UpdateCsr` took the CSR index as `[ADDR_WIDTH-1:0]`
(10 bits) while the read path used the full 12-bit `CsrIndex`. High CSR
addresses (`mhartid`, `mcycle`, `mvendorid`, `misa`) were truncated on write, so
those registers never updated and reads returned stale data — 100 scoreboard
mismatches. Fixed by widening the parameter to `csr_index_t`.

---

## Per-environment bin model

### CSR (`csr_subscriber_pkg.sv`) — 100%
- B5.4 additions: `SatpMode_cg` (bare, sv32 @32, sv39/48/57 @64), `SatpAsid_cg` (zero/ones/other), `TLBFlushAnyVA_cg`, `TLBFlushAnyAsid_cg`, `Flush_x_Any_cx`; SUM/MXR `yes` bins now at both XLEN. Predictor: `satp_cg` (MODE written 0, 1 / 8, 9, 10, unsupported 1..7 and 11..15 each x flush; ASID class x supported), `flush_cg` (SFENCE / MODE change x AnyVA x AnyAsid), `medeleg_cg` (bits 12, 13, 15), `mmu_cg` TVM set at both XLEN.
- `rst_cg`: idle{0}, operating{1}
- `CsrAccess_cg` *(iff rst)*: no_access{0}, access{1}
- `CsrOperation_cg` *(iff rst && CsrAccess)*: csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci; `ignore_bins` system (never under access)
- `CsrIndex_cg` *(iff rst && CsrAccess)*: fflags, frm, fcsr, mstatus, medeleg, mideleg, mie, mtvec, mscratch, mepc, mcause, mbadaddr, mcycle, mhartid; `ignore_bins` misa/mvendorid/mip (read-only under access)
- `Traps_cg`: all 13 trap causes
- `mret_cg`, `TimerInterrupt_cg`, `ExternalInterrupt_cg`, `SoftwareInterrupt_cg`, `TrapIsSet_cg`: {0},{1}
- `RoundingMode_cg`: RNE, RTZ, RDN, RUP, RMM, DYN
- Crosses: `CsrOperation × CsrIndex`; `Traps × mret` (`ignore_bins` trap-with-mret); `{Timer,External,Software}Interrupt × TrapIsSet`

### Decode (`decode_subscriber_pkg.sv`) — 100%
- `opcode_cg`: every claimed opcode space incl. AMO, plus other (illegal)
- `AmoOpE_cg`: all eleven decoded LR/SC/AMO* operations (legal AMO only)
- `ALUControlE_cg`: 18 ALU ops; `FPUControlE_cg`: 21 FPU ops
- `CsrOperationE_cg` (7), `CsrIndexE_cg` (17), `SelectorE_cg` (4), `MoveOperationE_cg`/`MoveOperationW_cg` (3), `RoundModeE_cg` (6), `funct3E_cg` (0-7)
- Control flags {0}/{1}: RegWriteE, FPURegWriteE, MemWriteE, BranchE, JumpE, ALUSrcE, CsrAccessE, EcallE, EbreakE, MRetE, FlushE, FPUValidE, RegWriteW, FPURegWriteW
- `IllegaleInstructionE_cg`: lo{0}; `ignore_bins` high (ValidInstructions generates only legal opcodes)
- `Rs1D_cg`, `Rs2D_cg` (all GPRs); `RdW_cg` (`ignore_bins` zero)
- Cross: `opcode × SelectorE`. (FP control×round and move×fpu-write crosses intentionally omitted — combinations are decoder-determined; covered by individual coverpoints and the FPU env.)

### Execute (`execute_subscriber_pkg.sv`) — 100%
- B5.4 additions: `SatpMode_cg`, `SatpAsid_cg`, `TLBFlushAnyVA_cg`, `TLBFlushAnyAsid_cg`, `Flush_x_Any_cx`; SUM/MXR `hi` at both XLEN.
- `ALUControlE_cg` (18), `funct3E_cg` (0-7), `CsrOperationE_cg` (7), `CsrIndexE_cg` (17), `SelectorE_cg`/`SelectorM_cg` (4), `FPUControlE_cg` (21), `RoundModeE_cg` (6), `MoveOperationE_cg` (3)
- `ForwardAE_cg`/`ForwardBE_cg`: {0,1,2,3,4}; `ForwardFloatingAE_cg`/`BE`: {0,1,2}
- Control flags {0}/{1}: BranchE, JumpE, RegWriteE, FPURegWriteE, CsrAccessE, ALUSrcE, MemWriteE, MRetE, EcallE, EbreakE, IllegaleInstructionE, Timer/Software/ExternalInterrupt, FPUValidE, PCSrcE, RegWriteM, MemWriteM, TrapIsSet
- `Rs1E_cg` (all GPRs); `RdE_cg` (`ignore_bins` zero)
- Data sign bins {neg,pos}: RD1E, RD2E, SignImmE, ALUOutM, WriteDataM
- Crosses: `ALUControl × funct3`; `funct3 × Branch`; `ForwardAE × ForwardBE`; `RegWriteE × FPURegWriteE` (`ignore_bins` both-low/both-high — `CantEqualize`)

### Hazard (`hazard_subscriber_pkg.sv`) — 100%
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
- Predictor (`tlb_predictor_pkg.sv`): entry array and round-robin pointer written from the card; exact hit/miss/PA/fault/VAFault, except where two valid entries match one address (any matching result accepted).
- Sequences: `tlb_seq` (pool-based random, overlapping pages on purpose) and `tlb_fill_seq` (full flush, 2..12 refills with distinct top VPN chunk, lookups of the refilled pages, mostly with the entry's ASID).
- SVA: existing plus `a_vafault_mode`, `a_flush_wins`, each with a cover.

### PMP (`pmp_subscriber_pkg.sv`)

- Full matches cross privilege (U/S/M), access type, TOR/NA4/NAPOT, lock bit and all 16 winning indices. No-match cases cross privilege with access type.
- RV64 also crosses partial matches with load/store, TOR/NA4, privilege, lock and winning index. Only naturally aligned 8-byte data accesses span two PMP granules, and every NAPOT region is aligned to at least 8 bytes.
- Range bins sample equal and reversed TOR bounds and an all-memory NAPOT entry. The scoreboard compares every access against the ISS byte-range model.

### PTW (`ptw_subscriber_pkg.sv`) — 100%
- `Side_cg` {instr, data}; `Kind_cg` {refill, page fault, access fault}; `Mode_cg` per XLEN (Sv32 on RV32; Sv39/48/57 on RV64); `Asid_cg` {0, low, high}; `Level_cg` refill level per XLEN
- `Case_cg`: {mode, outcome, level, side} built by a `with` clause per XLEN: refill at every level, V=0, R0W1, non-leaf D/A/U, PTE-read access fault at each level, pointer at level 0, misaligned superpage at levels 1+, N / PBMT / reserved bits (RV64 only)
- `Prio_cg`: single I, single D, D wins with both requesting, I served second; `Lat_cg` 0-3; `Hold_cg` 0-3 (faults)
- Stimulus changes satp (mode, PPN, ASID) after a single walk has started; SVA `a_refill_asid` and `a_level_down`
- No Svade/permission/PPN-range bins: those are TLB/PMP rules (B5.1, B5.3, B6.1)

### Memory (`mem_subscriber_pkg.sv`) — 100%
- `LoadSize_cg`: lb, lh, lw, lbu, lhu (+ lwu, ld at XLEN 64); `StoreSize_cg`: sb, sh, sw (+ sd)
- `Lane_cg`: every byte lane of the access address
- Crosses: `LoadSize × Lane`, `StoreSize × Lane` (`ignore_bins` misaligned lanes: EX traps them); `MemWriteM × CacheHitM`; `MemReadM × CacheHitM`; `SelectorM × RegWriteM`
- `CacheHitM_cg`: miss{0}, hit{1}; {0}/{1}: ValidM, MemReadM, MemWriteM, StallW, RegWriteM, FPURegWriteM, RegWriteW
- `SelectorM_cg`/`SelectorW_cg` (4), `MoveOperationM_cg` (3); FP flags {0}/{1}
- `RdM_cg` (`ignore_bins` zero); data sign bins {neg,pos}: ALUOutM, ReadDataW, ALUOutW
- `AmoOp_cg`: all eleven LR/SC/AMO* operations; `AmoSize_cg`: .W (+ .D at XLEN 64)
- Translation (B5.4, both XLEN; Sv32 on RV32, Sv39/48/57 on RV64): `Mode_cg` x `Priv_cg` (serviced access); `DataExc_cg` all four causes; `FlushKind_cg` {all, ASID, VA, VA+ASID}; `IWalk_cg` {none, refill, page fault, access fault}; `RefillLevel_cg` (0..1 / 0..4), `RefillG_cg`; `HitModeLevel_cg` {mode, page level} of a translated DTLB hit (only levels the mode has); `VaFault_cg` {mode, store, VAFault} (VAFault bins RV64 only); `HitClass_cg` {G page other ASID, G page same ASID, ASID match, VPN-only match under another ASID}; `PtePmp_cg` {NA4 region, R, PTE read denied} (`na4_straddle` = 8-byte PTE half inside an NA4 region, RV64 only). Bins that do not exist on a width are `with (FINAL_DATA_WIDTH ...)` or left out of the bin list.
- Predictor (`mem_flat_predictor_pkg.sv`): flat byte-exact memory, ISA load/store semantics, `ReadDataW` compared for loads only, MEM/WB held while `StallW`. A extension: LR/SC reservation and AMO* read-modify-write, committed once when MEM advances. `mem_top` adds a random external freeze (`ExtraStall`) so an SC / AMO* is held in MEM after its access is done.

### WriteBack (`writeback_subscriber_pkg.sv`) — 100%
- `SelectorW_cg` (4); `PCSrcE_cg`, `StallF_cg`, `TrapIsSet_cg`: {0}/{1}
- Data sign bins {neg,pos}: ALUOutW, ReadDataW, CsrOutW
- Crosses: `SelectorW × TrapIsSet`; `PCSrcE × StallF`

### FPU (`flp_subscriber_pkg.sv`) — 91.17% *(flagged)*
- `operation_cg` (21), `round_mode_cg` (6), `MoveOperation_cg` (3), `valid_cg`/`RegWrite_cg` {0}/{1}
- `InA_class_cg`/`InB_class_cg`: zero, denorm, normal, inf, nan (decoded from exponent/fraction)
- Status outputs {0}/{1}: busy, done, Overflow, Underflow, NaN, Inf, Zero, InvalidDiv
- Crosses: `operation × round_mode`; `InA_class × InB_class`
- **Open items:** none in the scoreboard (D33 fixed, see above). Both references (SV `flp_ref_pkg`, Python `fpu_golden.py`) treat exact cancellation `x + -x` as an exact zero, not an underflow (fixed 2026-10-23; only `x - x` was exempt). Remaining holes are FP-corner bins that need directed stimulus.

### Fetch (`fetch_subscriber_pkg.sv`) — 100%
- `rst_cg`: active{0}, idle{1}
- {0}/{1}: StallD, FlushD, CacheHitF (pins) and StallBit, FlushBit (driver requests, sampled by the monitor); `PCF_align_cg`: aligned{2'b00}
- Translation (B5.4): `Mode_cg` x `Priv_cg` (Bare + Sv32 / Sv39 / Sv48 / Sv57 by XLEN); `FlushKind_cg` {all, ASID, VA, VA+ASID}; `Walk_cg` {none, refill, page fault, access fault}; `RefillLevel_cg`, `RefillG_cg`; `HitModeLevel_cg` {mode, level} of a translated ITLB hit; `VaFault_cg` {mode, VAFault}; `HitClass_cg` {G other ASID, G same ASID, ASID match, ASID miss}
- Crosses: `StallD × FlushD` (`ignore_bins` flush while stalled); `CacheHitF × FlushD` (`ignore_bins` flush on a miss); `StallBit × FlushBit`
- The two ignored bins are impossible by the pipeline contract (a redirect is only raised when EX advances; a stall or miss stops EX), which `fetch_top` enforces with `FlushD = FlushBit & !StallD`.
