# Verification/Core/FPU

UVM environment for `Design/Core/Fpu/`.

- Top: `flp_top.sv` (run with `Scripts/regress.sh -t flp_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; exact SV reference `flp_ref_pkg` (result and fflags); SVA in the `*_sva.sv` file.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
