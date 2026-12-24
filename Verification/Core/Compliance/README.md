# Verification/Core/Compliance

Directed assembly programs and linker scripts for the compliance run.

- `priv_s_mode.S`, `priv_u_mode.S`, `priv_vm.S`, `priv_pmp.S`, `priv_sstc.S`, `pa_fault.S`, `fence_i_smc.S`, `f_state.S` (F state: FS, fflags, rm): privileged, virtual-memory, PMP and fence.i tests.
- `core_base_edges.S`, `core_reservation.S`, `core_counters_edges.S`, `core_priv_edges.S`: FENCE/OP-32/trap-value/x0 edges, LR/SC across traps, counter edges, permission-fault and FS-off edges; `core_priv_edges.S` also covers interrupts after xRET and CSR writes, WFI resume, HINTs, SFENCE.VMA forms and wrong-path fetch walks.
- `c_fetch.S`: compressed fetch, straddles (including FENCE.I over a buffered parcel) and second-parcel faults.
- `core_reset.S`: resets during cache, AMO, FP, walk, FENCE.I, S and U activity (the bench pulses reset on request).
- `core_straddle_irq.S`: interrupts on straddling fetches and a second-half fetch fault (the bench drives pulses on request).
- `link.ld`, `link_v.ld`: linker scripts (physical and virtual layouts).
- Built by `Program/build_tests.py` (`Scripts/regress.sh -c`); no SystemVerilog here, so no `files.f`.
- Run by `Verification/Core/Risc/` (`risc_compliance_test`).
