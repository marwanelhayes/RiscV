# Verification/Core/Execute

UVM environment for `Design/Core/Pipeline/execute_stage.sv`.

- Top: `execute_top.sv` (run with `Scripts/regress.sh -t execute_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; ALU, divider, forwarding; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md, ISA_M.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
