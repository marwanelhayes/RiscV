# Verification/Reference

Reference models the predictors and the commit checker compare against.

- `riscv_iss_pkg.sv`: ISA golden model (instruction-set simulator). `vm_ref_pkg.sv`: Sv32/39/48/57 translation reference. `flp_ref_pkg.sv`: exact FP reference.
- `spike/`: DPI-C wrapper and Makefile for Spike lock-step (`libspike_dpi.so`). `fpu_dpi/`: DPI-C Python golden for the FPU (`libfpu_ref.so`).
- Spec: riscv-unprivileged.pdf, riscv-privileged.pdf; the spec wins over Spike where they differ.
- Used by `Core/Risc/` (`risc_top`), `Core/Tlb`, `Core/Ptw`, `Core/FPU` (`flp_top`).
Source order: `files.f` (read with `-F`).
