# Verification/Core/Memory

UVM environment for `Design/Core/Pipeline/memory_stage.sv and Design/Core/Cache/`.

- Top: `mem_top.sv` (run with `Scripts/regress.sh -t mem_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Tests (`+UVM_TESTNAME`): `mem_test` (default: random, then directed groups); `mem_berr_test` (write-response errors). The directed groups include SC near the reserved address, and failed refills and page-table reads (requested word, another word, split access, stalled delivery).
- Checks: predictor plus scoreboard; flat-memory predictor, data RAM RAL, cache SVA; SVA in the `*_sva.sv` file.
- Cache shapes: `regress.sh` also runs `mem_top` with 4 and 32 ways in the D-cache and 30 % AXI stalls (row names `.w4` and `.w32`).
- Write-back errors: `regress.sh` also runs `mem_top` once per seed with `mem_berr_test`, where 20 % of the write-back responses are errors (row name `.berr`).
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
