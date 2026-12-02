# Verification/Core/Decode

UVM environment for `Design/Core/Pipeline/decode_stage.sv`.

- Top: `decode_top.sv` (run with `Scripts/regress.sh -t decode_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; GPR and FPR RAL; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
