# Design/Core/Csr

CSR file, trap and privilege logic.

- `csr_file.sv`: machine, supervisor and user CSRs, trap entry and return, delegation, interrupts.
- `csr_defs.sv`: bit-position macros, pulled in with `` `include`` (not in the filelist; `files.f` carries `+incdir+.` so `pmp.sv` and the CSR RAL package find it).
- Spec: riscv-privileged.pdf.
- Verified by `Verification/Core/CSR/` (`csr_top`, RAL checker) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
