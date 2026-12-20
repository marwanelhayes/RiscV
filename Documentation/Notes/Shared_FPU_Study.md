# One scalar FPU for RV32D and RV64D

**Design study · 17 December 2026 · No RTL changes**

**Recommendation.** Evaluate one 64-bit scalar FPU with one outstanding request, a shared FP32/FP64 fused multiply-add (FMA) datapath, one multi-format divide/square-root unit and one conversion path. Keep the existing core in charge of instruction legality, registers, hazards, memory faults and retirement. Start with a direct CVFPU evaluation behind the core’s existing interface. Keep the dual-engine prototype as a comparison point until the candidate passes the same correctness and timing tests.

A single interface can hide two complete arithmetic engines. The physical test for this proposal is **one FMA datapath serving both precisions**, including one significand multiplier, with no separate FP32 engine. Small per-format comparators, classifiers, exponent checks and packing logic are acceptable. A design with no duplicated format logic at all would require extra custom work.

## What the two sources establish

### PULP fpu_ss at `809e9a63`

The [subsystem overview](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/README.md#L1-L13) targets a 32-bit CORE-V XIF coprocessor for F or Zfinx. Its [configuration](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss_pkg.sv#L181-L238) enables F, disables D and NaN-box checking, and selects 32-bit floating-point and integer data. Both the [operand and result wires](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss.sv#L151-L187) and the [decoder](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss_decoder.sv#L46-L52) assume these widths. Changing `C_RVD` alone would leave these paths wrong.

There is [one FPnew instance](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss.sv#L617-L644). It receives an operation, source and destination formats, rounding mode and a tag. The configuration requests merged arithmetic and conversion blocks, but with only FP32 active it demonstrates no physical sharing between F and D.

The [controller](https://github.com/pulp-platform/fpu_ss/blob/809e9a63e3b627f4908ba4189ed26bbf7209ba25/src/fpu_ss_controller.sv#L136-L232) tracks dependencies, commit IDs and forwarding. A memory result can stall FPU output. Retain the principle that acceptance and completion are separate events. Leave the XIF buffers, scoreboards, private register file and CSR implementation out of this core. The wrapper assumes a host without memory exceptions and ties the FPU flush input low. Our core needs precise memory faults and cancellation.

### Mach, Schuiki, Zaruba and Benini, FPnew

[Figure 2 and §II-B](https://arxiv.org/pdf/2007.01530#page=4) separate the external request port from four operation groups. Each group can have format-specific pipelines or a multi-format pipeline. Sharing saves arithmetic duplication but can make FP32 pay for the wider pipeline and switching activity. Output arbitration allows several operations to be in flight. Our proposed adapter would limit admission to one.

| Published design | Arithmetic | Divide and square root | Implication |
|---|---|---|---|
| RI5CY, 32-bit FPU | Shared FP32 and smaller formats | Disabled | Demonstrates sharing at smaller widths. No D measurement. |
| Ariane, 64-bit FPU | Separate FP32 and FP64 FMA pipelines, 3 and 4 cycles | Shared, 11 and 21 cycles respectively | The authors chose independent FMA pipelines to preserve narrow-format performance. |

[Tables I and II, §III](https://arxiv.org/pdf/2007.01530#page=6) also show shared conversion hardware and separate comparisons. Both are legitimate engineering choices. Neither experiment measures our scalar shared F/D design. In [Ariane’s area breakdown, Fig. 6](https://arxiv.org/pdf/2007.01530#page=8), the FMA units account for 160 of 247 kGE, roughly 65% of that multi-format, SIMD-capable FPU. This prioritizes the FMA for study. **65% is not an area saving estimate.**

## Candidate configuration and integration traps

The [subsystem’s dependency](https://github.com/pulp-platform/fpu_ss/tree/809e9a63e3b627f4908ba4189ed26bbf7209ba25) pins FPnew at `79e45313`. A separate [CVFPU snapshot](https://github.com/openhwfoundation/cvfpu/tree/e02e0ad8d9871d0ac3ba032151d9049141a2ea27) at `e02e0ad8` is the stronger starting point for a feasibility test. These revisions use different divider interfaces.

| Component | Proposed choice | Evidence and constraint |
|---|---|---|
| Formats | 64-bit datapath, FP32 and FP64 only, NaN boxing on, vectors off. INT32 on both cores, INT64 only on RV64. | The [RV32D preset](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_pkg.sv#L221-L235) enables vectors. Override that field explicitly. |
| ADDMUL | `MERGED` for both formats. Use the instruction precision for source and destination on ordinary FMA. | The [generator](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_opgroup_block.sv#L169-L199) builds one multi-format slice. The [FMA](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_fma_multi.sv#L467) has a common product and [destination-specific rounding inputs](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_fma_multi.sv#L780-L818). |
| DIVSQRT | `MERGED`, evaluate `THMULTI` with full precision. | The [old revision](https://github.com/openhwfoundation/cvfpu/blob/79e453139072df42c9ec8f697132ba485d74e23d/README.md#L41-L42) reports one-ulp and inexact-flag errors in its PULP divider. Its E906 alternative is FP32-only. The [newer C910 path](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_opgroup_multifmt_slice.sv#L269-L324) supports both formats and requires independent validation. |
| CONV | `MERGED` for S↔D and integer conversions. Carry source and destination precision separately. | [One scalar lane](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_opgroup_multifmt_slice.sv#L189-L196) is sufficient. Respect signedness, saturation and XLEN legality. |
| NONCOMP | `PARALLEL` for comparisons, min/max, sign injection and classification. | The merged branch is empty in [the pin](https://github.com/openhwfoundation/cvfpu/blob/79e453139072df42c9ec8f697132ba485d74e23d/src/fpnew_opgroup_multifmt_slice.sv#L327-L330) and [the candidate](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_opgroup_multifmt_slice.sv#L342-L346). A fully shared comparator would need its own implementation. |

### Contract with the core

1. **Issue once.** Present valid independently of ready. [CVFPU qualifies ready with valid](https://github.com/openhwfoundation/cvfpu/blob/e02e0ad8d9871d0ac3ba032151d9049141a2ea27/src/fpnew_top.sv#L78-L96), so waiting for ready before asserting valid can deadlock. Hold the request stable until acceptance. Record destination, type, formats and resolved rounding mode. Block a second acceptance until completion or cancellation.
2. **Complete once.** Keep payload, flags and destination together through stalls. Handle same-cycle responses or insert a registered boundary. Hold an unconsumed result stable. Update architectural state and sticky flags only on live retirement. Flush or discard killed responses before reusing the slot. Verify reset while idle, executing and stalled.
3. **Preserve register semantics.** Keep 32 × 64-bit FPRs and 64-bit FP forwarding at both XLENs. Box narrow writes with upper ones. Arithmetic treats malformed narrow inputs as canonical NaNs. Transfers out use the low bits, preserving payloads. Enforce RV64-only instructions such as FMV.X.D and FMV.D.X in decode. See [RISC-V D v2.2](https://docs.riscv.org/reference/isa/v20260120/unpriv/d-st-ext.html).
4. **Round once.** A double FMA followed by conversion to single can be wrong. For round-to-nearest-even, try `FMADD.S(0x3f800001, 0x3fc00000, 0xa1800000)`. The exact product is midway between adjacent FP32 values. Adding −2⁻⁶⁰ puts the exact sum just below the midpoint. Direct rounding yields **0x3fc00001** with NX set. Rounding first to FP64 loses the offset and the FP32 tie selects **0x3fc00002**. Checked with exact rational arithmetic.

## What this changes for the existing D prototype

The current [risc_fpu](../../Design/Core/Fpu/risc_fpu.sv) fixes precision at elaboration. Its [FMA](../../Design/Core/Fpu/flp_fma.sv) also fixes the significand width and sequential multiplier parameters. The detached D prototype routes requests to separate SINGLE and DOUBLE instances. Turning one parameter into an input would leave fixed arithmetic widths, exponent biases and rounding positions throughout the design. A custom shared datapath is a substantial redesign. A direct library adapter is the smaller experiment, subject to tool support, dependency review and synthesis.

| Seed-1 observation on the detached prototype | Effect of the proposed change |
|---|---|
| RV32 accepted a single request during a double operation. Both engines were busy at 304 ns and busy coincided with done at 374 ns. | Removing the two-engine selector eliminates this exact race. Independent groups inside CVFPU can still overlap without the admission rule. Retest S→D and D→S under stalls. |
| Reset checks observed boxed zero where the interface expected raw zero. | Define idle/reset payload independently of valid FP32 writeback. Test both. |
| Changing only the unused upper half of Spike’s reset FPR container cleared two mismatches on each width in a diagnostic replay. | Reference initialization is independent of arithmetic hardware. Revalidate the reference before classifying arithmetic failures. |
| RV32 misaligned FLD checks disagreed with the core’s access policy. A first-word fault was checked as a completed two-word load. | Preserve the local split-access policy. Check causes 4/6 and fault addresses for non-word-aligned RV32 double transfers. Test both fault positions and suppress failed-load writeback. |

The failing run does not establish a general FP64 arithmetic defect. It also cannot certify the arithmetic until issue, reset and reference checks are reliable.

## Decision test

- **Function first.** Compare exact result bits and all five flags against an independent reference on RV32 and RV64. Exercise all five rounding modes and dynamic selection, FMA cancellation, signed zero, subnormals, ties, NaNs, boxing, conversion bounds and divide/sqrt remainder cases. Repeat with randomized stalls, resets and kills. Require one retirement per live request and none for killed requests.
- **Integration.** Run existing F regressions, D compliance, mixed instruction streams, precise split-load/store faults and commit comparisons. Include negative controls for unboxed operands, duplicated acceptance, double rounding and flag loss.
- **Hardware.** Inspect the synthesized hierarchy for a single shared product datapath. Compare the existing F-only build, a functionally corrected dual-engine baseline and the shared candidate under identical technology, clock constraints and workloads. Record area, timing slack, FP32/FP64 latency, dependent-chain stalls, mixed-workload cycles and, where available, switching power. A pipelined multiplier can cost more than two sequential ones.
- **Adopt only after measurement.** Require correctness, timing closure and a measured area or energy benefit at an acceptable FP32 performance cost. If FP32 latency dominates, evaluate parallel ADDMUL within the same external interface. That option gives up physical multiplier sharing. No area, power or speedup claim is supported yet.

Two independent SubQ Savant reviews covered the public subsystem RTL and the paper. The configuration above reconciles their recommendations with the dependency sources. No implementation, synthesis or simulation of the candidate was performed.
