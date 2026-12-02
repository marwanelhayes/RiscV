# Verification/Core/Pmp

UVM environment for `Design/Core/Mmu/pmp.sv`.

- Top: `pmp_top.sv` (run with `Scripts/regress.sh -t pmp_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; PMP match and permission checks; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/PMP.md, modules/PMP_CHECKER.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
