# Verification/Core/Memory

UVM environment for `Design/Core/Pipeline/memory_stage.sv and Design/Core/Cache/`.

- Top: `mem_top.sv` (run with `Scripts/regress.sh -t mem_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; flat-memory predictor, data RAM RAL, cache SVA; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/ISA_A.md, modules/AMO_UNIT.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
