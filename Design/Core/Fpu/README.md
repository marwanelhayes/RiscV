# Design/Core/Fpu

Single-precision floating-point unit.

- `risc_fpu` (wrapper), `flp_add_sub`, `flp_mul`, `flp_div`, `flp_sqrt`, `fpu_decoder`, `fp_reg_file`, `lzc_wr`, `wallace_tree`.
- Spec: `Documentation/Spec/linux/ISA_F_D.md`; riscv-unprivileged.pdf (F extension).
- Verified by `Verification/Core/FPU/` (`flp_top`: SV reference `flp_ref_pkg` and the Python golden over DPI-C) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
