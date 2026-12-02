# Verification/Core/WriteBack

UVM environment for `Design/Core/Pipeline/wb_stage.sv`.

- Top: `writeback_top.sv` (run with `Scripts/regress.sh -t writeback_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; write-back select; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
