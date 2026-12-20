# From the first D prototype to one shared FPU

**17 December 2026 · Implementation paused · Verification and merge deferred**

The processor is keeping the RISC-V D extension. The architecture changed from two precision-specific execution engines to one scalar execution unit for both formats. The new code is an isolated draft. The post-merge regression running on the main tree cannot qualify this draft.

## How the design changed

**8 December — B9.7.** The first design reused two parameterized versions of the existing FPU. One computed binary32 and the other binary64. A wrapper selected a result, handled narrower values inside 64-bit registers and dispatched format conversions. The approach reused arithmetic, but duplicated substantial hardware and gave two independently busy engines responsibility for one instruction stream.

**17 December — reproduce before redesigning.** A seed-1 diagnostic exercised four testbenches at both XLENs on the archived design. The shell returned success even though seven of eight rows failed. Only RV64 memory passed. The count below is the number of reported errors, including repeats. Two runs reached the 100-error reporting limit.

| Archived testbench | RV32 | RV64 | What the evidence showed |
|---|---:|---:|---|
| FPU | 100 | 100 | A single request appeared while the double unit was busy at 294 ns. Both were busy at 304 ns. Busy and done overlapped at 374 ns. Reset also produced boxed zero on an idle interface expecting zero. |
| Execute | 25 | 23 | Both widths had 23 reset differences. Two extra RV32 cases involved non-word-aligned FLD at `0x1d5f78a3` and `0x1194d1a5`. The platform's intended load-misalignment cause is 4. |
| Memory | 6 | 0 | At 373515 ns the first word faulted. The assertion expected a doubleword assembled from the low word twice. No second word had arrived. Only the first failing cycle was replayed. |
| Core | 7 | 7 | Five reset observations and two Spike differences per width. In a replay, setting only the unused upper half of Spike's 128-bit register container to ones removed the two Spike differences. The architectural low 64 bits remained zero. |

These observations identify separate interface, model and checking problems. They leave the accuracy of the arithmetic open. The team parked the old D-REPAIR wrapper patch, retained its evidence and started from the newer processor tree so that the Linux, PMP and memory work would survive.

## Why share the arithmetic?

The [architecture study](Shared_FPU_Study.md) examined PULP's [fpu_ss configuration](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss_pkg.sv#L181-L238) and [the FPnew paper](https://arxiv.org/pdf/2007.01530#page=4). That subsystem uses a 32-bit configuration. The underlying FPnew design supports alternative ways to group formats. [Wally](https://github.com/openhwfoundation/cvw/blob/4a741a101ad5f04d494d7c2a8c1e17d099ad463e/src/fpu/fpu.sv#L228-L265) and [Snitch](https://github.com/pulp-platform/snitch_cluster/blob/8142c0f2da6b08dd60f2169d15fb4079a9f44a76/hw/generated/snitch_cluster_wrapper_pkg.sv#L128-L207) informed the sharing decision. [CVA6](https://github.com/openhwfoundation/cva6/blob/742dc82a0c706e0a3bfb98b709fd3ee06d50d12a/core/fpu_wrap.sv#L78-L99) illustrates why one wrapper does not establish one physical multiplier. OpenTitan's Ibex configuration does not provide a scalar F/D implementation to reuse.

The project chose one physical path to avoid duplicated arithmetic and to give request ownership to one place. Separate engines can offer greater throughput in other designs. The cost in single-precision latency, area, timing and power remains unmeasured. No third-party FPU IP was integrated.

## What is in the local draft?

FPU-FD is the final integration ticket. FD-CORE carries the shared unit and the D implementation together. The old B9.7 and D-REPAIR work remains historical.

| Area | Current design intent and source locations |
|---|---|
| Interface | `execute_stage.sv` instantiates one `risc_fpu.sv`. Capture format, operands, mode and operation on acceptance, issue one request and retain result and flags under backpressure. A reset clears the response. Check kill, drain and retirement before relying on this protocol. |
| Arithmetic | Unpack S exactly into the wider representation. Use one `flp_fma.sv` and `booth_multiplier_seq.sv`. Preserve the discarded tail through the S rounding boundary. Integer conversions use the same path at both precisions. |
| Long operations | The local `flp_divsqrt.sv` uses one partial result and a common trial subtraction for restoring division and digit-by-digit square root. The active file list selects this module. The old separate files remain available for comparison. |
| Registers and ISA | Keep FLEN at 64 on both XLENs. Carry all FP bits through bypass and writeback. Box narrow writes, check narrow computational inputs, and preserve raw transfer payloads. Decode the RV64-only operations separately. |
| Memory and exceptions | RV32 word-aligned FLD/FSD use two words. The project traps other RV32 double addresses before access. Distinguish a low fault from a high fault and identify any partial store effects. |
| Verification | The draft updates generators, compressed-reference decoding, unit and pipeline checks, the local ISS, Spike reset handling and commit observation. It retains the existing independent floating-point reference package. |

The [manual cross-check](FPU_FD_Spec_Checks.md) links the January 2026 edition of both local manuals. F and D are chapters 21 and 22 in this edition. Section 29.2 makes Zcd necessary when both C and D are present. The stack forms allow f0. A prime field of zero selects f8. Both details corrected mistakes in initial standalone expansion and oracle proposals.

## Evidence available before the pause

The compressed decoder diagnostic compared all 49,152 compressed parcels at each width with zero mismatches. That checks expansion, not execution of the resulting loads and stores.

The shared-core seed-1 smoke run started at 14:37:31 Cairo time. The RV32 FPU log reported no UVM errors and 1,136 of 1,136 functional bins hit. The RV32 core log recorded 1,460 commits with zero mismatches against each of the local ISS and Spike. Those observations cover one seed and do not establish full F/D coverage.

**First unresolved failure.** RV32 memory reported 100 instances of “faulting FP load wrote an FPR”. The isolated memory bench drives FlushW from TrapPendingM but omits DataExcM. In the processor, execute includes DataExcM in the exception input, the CSR logic takes the exception at commit, and the hazard unit derives FlushW from TrapTakenM. This discrepancy is a concrete lead. A rerun is needed to determine whether it accounts for every failure. Preserve the no-write assertion.

The smoke run was intentionally stopped at 14:41:11 during RV64 work. There is no completed two-width result. The logs predate any later standalone divider submission. No full shared-FPU regression, synthesis comparison, formal sign-off or mutation campaign was completed.

## Final Savant handoff

SubQ Savant supplied standalone compressed decoder and reference proposals. They were adapted locally using the manual corrections above. The request for a complete remote divider timed out after 30 minutes. A smaller retry delivered `fp_digit.sv`, an independent combinational step for division and square root. It selects the incoming partial remainder and trial term, uses one subtraction and appends the accepted digit to the partial result.

That step is an **uncompiled, untested proposal**. It omits the state machine, special values, rounding and exception generation. The local complete module was written separately and is the version in the paused file list. No additional tests ran after the final delivery. Keep the proposal separate so that a later comparison does not accidentally add a second datapath.

## Where to resume

1. Read the [ISA cross-check](FPU_FD_Spec_Checks.md) and resolve the standalone memory flush discrepancy. Replay the original fault with the no-write assertion intact. Compare first- and second-word fault behavior to the processor, including the fault address and observed stores.
2. Review the local divider against the independent step. Add the single-rounding FMADD.S counterexample and verify cancellation, held integer results, reset, simultaneous kill and completion, and alternation between formats. Obtain an independent review of the changes.
3. Refresh the PMP integration proof on current inputs. Run lint and the initial 80 regression rows plus 8 held-out rows with negative controls and nonempty ISS and Spike comparisons.
4. Complete the final automation for actual changed modules. Run the full compliance, Linux, coverage and mutation plans. Inspect elaborated and mapped hardware for a single product, accumulator, divide/square-root recurrence and conversion path. Report area and timing under the same constraints as the F-only baseline.
5. Merge only after the evidence is complete. The [Lean feasibility study](Lean_Verification_Study.md) describes a separate optional experiment. Lean is not a prerequisite.
