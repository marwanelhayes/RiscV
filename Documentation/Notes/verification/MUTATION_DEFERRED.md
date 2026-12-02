# Deferred: mutation run 2026-11-30 (B4 → B7 rows) — 2 surviving mutants + compliance baseline FAILs

Status: **DEFERRED** (owner will look into it later). Nothing here is fixed yet.

## Run

- Tree set: `/home/marwan-ahmed/Work/mutants` (108 mutants + `baseline`), built from HEAD e9fe565 + the uncommitted B7 working tree.
- Command: `python3 Scripts/mk_mutants.py run /home/marwan-ahmed/Work/mutants 10 1`, then `check` → `/home/marwan-ahmed/Work/mutants/check.log`.
- Result: **106 / 108 caught**. Baseline: 23 failing (log, ID) pairs ignored (= the 21 known compliance FAILs below).
- Pitfall hit on the first pass: `build . <outdir>` (relative repo) made every tree's `ThirdParty -> ./ThirdParty` self-link, so
  compliance never ran (`riscv-tests not found`) and 8 mutants falsely survived. Fixed by repointing the links and rerunning
  baseline + the 8. Always pass an absolute repo path to `build` (or make `Scripts/mk_mutants.py:176` use `os.path.abspath(repo)`).
  Invalid first-pass verdict kept in `/home/marwan-ahmed/Work/mutants/first_pass/check.log`.

## Surviving mutants (test gaps)

| Mutant | Row | Mutation | Expected to be caught by | Notes |
|---|---|---|---|---|
| `mip_base` | `Scripts/mk_mutants.py:52` (`csr_file.sv`) | `CsrBase[`SE_I] = MipSeipSw;` → `CsrBase[`SE_I] = MipValue[`SE_I];` (mip read returns the external-line-ORed SEIP instead of the software SEIP bit) | COMPLIANCE, ISS_CHK, SPIKE_CHK, csr_scoreboard, csr_reg_checker (csr_top, risc_top) | Was caught in the B5.4 run (2026-11-28) only by csr_top after the B5.4 `csr_predictor` change (csr_reg_checker mip 0x222 vs 0x22). Survives now: 0 UVM errors in csr_top x32/x64. Likely the B7 Sstc/PLIC mip changes (STIP/SEIP wiring) made the predictor/stimulus stop exposing the difference — check whether csr_top still drives the external SEIP line while the software SEIP bit differs. Lock-step (ISS/Spike) never caught it. |
| `sc_ram` | `Scripts/mk_mutants.py:79` (`memory_stage.sv`) | `!DataPmaExists \|\|` → `(!DataPmaExists && !(AmoM && AmoOpM == AMO_SC && !ScOkM)) \|\|` (a *failed* SC to a non-existent PMA region no longer raises an access fault) | COMPLIANCE, ISS_CHK, SPIKE_CHK, mem_scoreboard (risc_top) | New B7 row. No test issues an SC (with a lost reservation) to an address outside every PMA region, so the mutated path is never exercised. Needs a directed test (risc_top or SoC suite) doing `sc.w` / `sc.d` without a reservation to an unmapped address, expecting store access fault (cause 7). |

## Compliance baseline FAILs (accepted, known)

21 failing tests = 23 (log, ID) pairs (`*-v-ma_data` report under 2 IDs each). These fail on the unmutated core and are ignored when
scoring mutants. All are already scheduled to be fixed by **B9** (`Documentation/Notes/blocks/B9.md`, "Current FAIL / SKIP list and
root causes" — full evidence there). The B9 card's line numbers are at HEAD e9fe565.

How to read the logs: riscv-tests ends with `tohost = (TESTNUM << 1) | 1337` on an unexpected trap, so `0x53b` = test 2,
`0x53f` = test 6, `0x539` = test 0/1.

| Tests | Count | IDs | What fails | Why | Fixed in |
|---|---|---|---|---|---|
| `rv32uf-p-{fadd,fcmp,fcvt_w,fdiv,fmadd,fmin,ldst}`, `rv64uf-p-{same 7}` | 14 | COMPLIANCE | `tohost = 0x53b`, illegal-instruction trap at test 2 | Test 2 starts with `flw`. LOAD-FP / STORE-FP opcodes don't exist (`shared_pkg.sv` `opcode_t`), so `opcode_decoder` flags FLW illegal (ISS does the same). Behind that: no IEEE `fflags` accrual (every `TEST_FP_OP*_S` checks `fsflags`), no FMA opcodes / no third FPR read port (`fmadd`), no NV on `fmin`/`fcmp`. | B9 W1 + W3 |
| `rv32uf-p-recoding`, `rv64uf-p-recoding` | 2 | COMPLIANCE | `tohost = 0x539` | `flw ft0,-328(a0)` runs before any TESTNUM is set → same FLW illegal trap. | B9 W1 + W3 |
| `rv64uf-p-fcvt` | 1 | COMPLIANCE | `tohost = 0x53f` (test 6) | Test 6 is `fcvt.s.l`. RV64 FCVT.L[U].S / FCVT.S.L[U] are not decoded (`fpu_decoder` only takes rs2 = 00000/00001), and the FPU integer path is 32-bit only. `rv32uf-p-fcvt` passes (no L forms). | B9 W1 + W3 |
| `rv32ui-p-ma_data`, `rv64ui-p-ma_data` | 2 | COMPLIANCE | `tohost = 0x539`, load-address-misaligned trap | Test 1 is `lh t2, 1(s0)`. The core traps on misaligned loads/stores, which the spec allows (unpriv §2.6), but the test assumes an EEI where misaligned accesses succeed (Zicclsm) and the -p env has no emulation handler. Spike fails it too without `zicclsm` in its ISA string. | B9 W5 |
| `rv32ui-v-ma_data`, `rv64ui-v-ma_data` | 2 | risc_compliance_test + ISS_CHK | no tohost, timeout (~201k cycles) | Same misaligned trap, taken in U mode. Cause 4 is not delegated in the -v env, so it reaches M `trap_vector: j wtf` → `terminate()` in M with the S/U context → store access fault → re-enters `trap_vector`, loops until timeout. Secondary symptom of the row above. | B9 W5 |

Also known (not FAILs, not in the 23): `rv{32,64}mi-p-breakpoint` are SKIPped (`Program/build_tests.py` `OUT_OF_SCOPE`) —
no `tselect` CSR (0x7A0); fixed by B9 W0 (zero-trigger Sdtrig).

## To pick up

1. `mip_base`: find why csr_top no longer catches it after B7; tighten predictor/stimulus (or add a directed check) so the external SEIP line and the software SEIP bit differ while mip is read.
2. `sc_ram`: add a directed test — failed SC to an unmapped address → store access fault.
3. Rescore: rebuild only those two trees' logs (`rm -rf <tree>/logs`) and rerun `mk_mutants.py run` (finished trees are skipped), then `check`.
4. Compliance FAILs: no action outside B9.
