# Design/Core/Fpu

Floating-point unit, single (SINGLE) or double (DOUBLE) precision by the PRECISION parameter.

- `risc_fpu` (wrapper), `flp_fma` (FADD, FSUB, FMUL and the four fused multiply-add forms, one rounding), `booth_multiplier_seq`, `flp_divsqrt` (FDIV and FSQRT), `fpu_decoder`, `fp_reg_file`, `lzc_wr`.
- Spec: riscv-unprivileged.pdf (F extension).
- Verified by `Verification/Core/FPU/` (`flp_top`: SV reference `flp_ref_pkg` and the Python golden over DPI-C) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
