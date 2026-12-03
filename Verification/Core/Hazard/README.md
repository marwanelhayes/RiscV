# Verification/Core/Hazard

UVM environment for `Design/Core/Pipeline/hazard_unit.sv`.

- Top: `hazard_top.sv` (run with `Scripts/regress.sh -t hazard_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; stall, flush and forwarding; SVA in the `*_sva.sv` file.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
