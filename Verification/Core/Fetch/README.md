# Verification/Core/Fetch

UVM environment for `Design/Core/Pipeline/fetch_stage.sv`.

- Top: `fetch_top.sv` (run with `Scripts/regress.sh -t fetch_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; RAL model of the instruction ROM and backdoor image check; SVA in the `*_sva.sv` file.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
