# Would Lean shorten processor verification?

**Decision, 17 December 2026.** Keep the existing regression flow. Defer a small Lean 4 experiment on the shared FPU. The likely saving is discovering an arithmetic error before running a core simulation. There is no measured Lean speedup on this processor.

## What the timings tell us

On 17 December the successful pre-merge LX-MUT run recorded simulation at 09:15:18, the Linux holdout at 09:24:59 and mutation at 13:06:23 Cairo time. That last interval was **3 h 41 min 24 s**. It includes scheduling and setup. Both XLENs together had 98 mutants, of which 12 were equivalent and 86 were caught. The post-merge simulation later completed 612 rows.

Lean could help explain why two bit expressions agree, or produce an input where they differ. A claim about a mathematical function alone cannot establish that the compiled processor implements it. The current mutation runs still have to inject faults, exercise the design, compare results and demonstrate that the controls work. For elapsed time today, running independent jobs in separate working directories and stopping failed controls early have more direct effects. The historical timings do not estimate Lean throughput.

## What was used

No Lean library was installed, linked, built or benchmarked. This was a review of upstream documentation. The project uses SystemVerilog/UVM under Questa, the independent [floating-point package](../../Verification/Reference/flp_ref_pkg.sv), the [instruction-set simulator](../../Verification/Reference/riscv_iss_pkg.sv), and [Spike through DPI-C](../../Verification/Reference/spike/spike_dpi.cc). The UVM predictor and the local ISS share arithmetic code, so their agreement is only one arithmetic implementation's evidence. Spike provides a separate comparison. The local [ISA concordance](FPU_FD_Spec_Checks.md) identifies the architectural rules an additional model must follow.

## Candidate libraries and tools

| Upstream source reviewed | Useful capability | Limitation for this project |
|---|---|---|
| [Lean 4 Std, bv_decide](https://lean-lang.org/doc/reference/latest/find/?domain=Verso.Genre.Manual.section&name=The-Lean-Language-Reference--Release-Notes--Lean-4___12___0-_LPAR_2024-10-01_RPAR_--Language-features___-tactics___-and-metaprograms) and [solver configuration](https://lean-lang.org/doc/api/Std/Tactic/BVDecide/Syntax.html) | Decide fixed-width Boolean and bit-vector properties using SAT with a checked certificate. Start with boxing, extraction and sticky-bit logic. | A hand-written Lean model can differ from the SystemVerilog. Full-width nonlinear or iterative arithmetic can be expensive. A timeout leaves the question open. |
| [Sparsa/IEEE754](https://github.com/Sparsa/IEEE754) | The README describes binary32 and binary64 arithmetic including FMA and square root, with a C interface for co-simulation. A candidate for independent vector generation. | The example exports return raw results. Confirm the flag interface, all five rounding modes, NaN policy and tininess before relying on it. RISC-V boxing and retirement remain separate. |
| [Beneficial-AI-Foundation/FloatSpec](https://github.com/Beneficial-AI-Foundation/FloatSpec) | Lean port of Flocq, useful for reasoning about precision, format boundaries, rounding and exact intermediate values. | Requires mapping abstract arithmetic to encodings and proving the relevant assumptions. Read the project's status and the statements used in each proof. |
| [lean-dojo/FloatLib](https://github.com/lean-dojo/FloatLib) | Configurable arithmetic and proofs by computation for concrete inputs. Useful for independently checking a difficult numerical vector. | Upstream benchmarks concern its own operations. They cannot predict the time needed for an RTL regression. |
| [opencompl/riscv-lean](https://github.com/opencompl/riscv-lean) and [opencompl/sail-riscv-lean](https://github.com/opencompl/sail-riscv-lean) | Links RISC-V instruction semantics to Sail. Useful examples of extracting simpler bit-vector specifications. | The polished RV64 support table lacks the F/D coverage needed here. The generated repository describes its backend as work in progress. Neither establishes full RV32D and RV64D behavior here. |
| [CircuitProver-SV](https://github.com/muzafferkal/circuitprover-sv) | Demonstrates checking a Lean model against Verilator on small parameterizations. | Correspondence at reduced widths alone does not prove the real 24-bit and 53-bit significand paths. |

## Deferred pilot

1. Pin a Lean toolchain and exact dependency revisions in an isolated directory. Start with Std alone. Record build time separately from warm checks, and review theorem assumptions and any unchecked declarations.
2. Use §22.2 of the [local unprivileged manual](../Spec/riscv-unprivileged.pdf#page=140) to specify narrowing a 64-bit register. Valid boxes preserve the low word. Malformed boxes produce the canonical single NaN for computation. Transfers preserve the low word in either case. Intentionally apply the computational rule to a move and require a counterexample.
3. Check the rounding decision on an exact tie and on both sides of it. The key example is FMADD.S with operands `3f800001`, `3fc00000`, `a1800000` in RNE. The product is an exact single-precision midpoint. Adding −2⁻⁶⁰ puts it just below. Expect `3fc00001` and NX. First rounding to binary64 nearest loses the perturbation and the subsequent tie goes to `3fc00002`. Distinguish a proof of the final rounding rule from a proof that the datapath preserved every discarded bit.
4. Export the counterexamples as existing bench inputs. Compare the actual RTL, Spike and the local model, including flags. Require faulty variants to fail. If a proof will replace a check, establish equivalence to the actual RTL for the full checked domain first.
5. Compare time to the first useful failure, peak memory, time to reproduce and maintenance effort against the existing directed test. Adopt the pilot only if it finds defects sooner or proves an important property the current flow misses. Keep pipeline hazards, split faults, CSR ordering, Linux boot, synthesis and mutation checks in the existing flow.

This is an experiment proposal. No test or acceptance criterion changed.
