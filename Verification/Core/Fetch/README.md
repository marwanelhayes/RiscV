# Verification/Core/Fetch

UVM environment for `Design/Core/Pipeline/fetch_stage.sv`.

- Top: `fetch_top.sv` (run with `Scripts/regress.sh -t fetch_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; RAL model of the instruction ROM and backdoor image check; SVA in the `*_sva.sv` file.
- `fetch_test` runs random items, then directed groups. They include failed I-cache refills: an instruction access fault without a repeated read when the requested word fails, and the correct instruction when only another word of the line fails.
- Cache shapes: `regress.sh` also runs `fetch_top` with 4 and 32 ways in the I-cache (parameter `WAY`, row names `.w4` and `.w32`) and 30 % AXI stalls (`+AXI_STALL_PCT`).
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
