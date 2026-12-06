# Verification/Core/Execute

UVM environment for `Design/Core/Pipeline/execute_stage.sv`.

- Top: `execute_top.sv` (run with `Scripts/regress.sh -t execute_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; ALU, divider, forwarding; SVA in the `*_sva.sv` file.
- Traps: only LR/SC/AMO* check address alignment in EX (misaligned -> access fault 5 for LR, 7 for SC/AMO*, tval = address); plain misaligned loads and stores do not trap there (Unpriv §2.6, §13.2, §13.4). The memory stage reports a data fault with `DataExcM` / `DataExcCauseM` / `DataTvalM`, which the predictor uses as the CSR `mtval`.
- C extension: `PCE = PCPlus4E - (IsCompressedE ? 2 : 4)`; a taken branch/jump target with bit 1 set is legal (IALIGN = 16); `IsCompressedM` follows EX/MEM.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
