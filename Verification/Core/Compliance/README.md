# Verification/Core/Compliance

Directed assembly programs and linker scripts for the compliance run.

- `priv_s_mode.S`, `priv_u_mode.S`, `priv_vm.S`, `priv_pmp.S`, `priv_sstc.S`, `pa_fault.S`, `fence_i_smc.S`: privileged, virtual-memory, PMP and fence.i tests.
- `link.ld`, `link_v.ld`: linker scripts (physical and virtual layouts).
- Built by `Program/build_tests.py` (`Scripts/regress.sh -c`); no SystemVerilog here, so no `files.f`.
- Spec: `Documentation/Spec/linux/PRIV_ARCH.md`, `MMU_SV32_SV39.md`, `PMP.md`, `ISA_ZIFENCEI.md`.
- Run by `Verification/Core/Risc/` (`risc_compliance_test`).
