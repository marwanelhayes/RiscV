# Verification/Core/Ptw

UVM environment for `Design/Core/Mmu/ptw.sv`.

- Top: `ptw_top.sv` (run with `Scripts/regress.sh -t ptw_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; page-table walk checked against `vm_ref_pkg`; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/MMU_SV32_SV39.md, modules/PTW.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
