# Design/Core/Mmu

Address translation and physical memory protection.

- `tlb.sv`: translation look-aside buffer, Sv32/Sv39/Sv48/Sv57, ASID. `ptw.sv`: hardware page-table walker. `pmp.sv`: PMP checker.
- Spec: `Documentation/Spec/linux/MMU_SV32_SV39.md`, `PMP.md`, `modules/TLB.md`, `modules/PTW.md`, `modules/PMP_CHECKER.md`.
- Verified by `Verification/Core/Tlb/` (`tlb_top`), `Ptw/` (`ptw_top`), `Pmp/` (`pmp_top`), plus `Risc/` privileged tests.
- `pmp.sv` includes `csr_defs.sv` from `../Csr`.
Source order: `files.f` (read with `-F`).
