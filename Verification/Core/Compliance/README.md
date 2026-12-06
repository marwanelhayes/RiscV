# Verification/Core/Compliance

Directed assembly programs and linker scripts for the compliance run.

- `priv_s_mode.S`, `priv_u_mode.S`, `priv_vm.S`, `priv_pmp.S`, `priv_sstc.S`, `pa_fault.S`, `fence_i_smc.S`, `f_state.S` (F state: FS, fflags, rm): privileged, virtual-memory, PMP and fence.i tests.
- `link.ld`, `link_v.ld`: linker scripts (physical and virtual layouts).
- Built by `Program/build_tests.py` (`Scripts/regress.sh -c`); no SystemVerilog here, so no `files.f`.
- Run by `Verification/Core/Risc/` (`risc_compliance_test`).
