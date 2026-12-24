# Verification/Core/Execute

UVM environment for `Design/Core/Pipeline/execute_stage.sv`.

- Top: `execute_top.sv` (run with `Scripts/regress.sh -t execute_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; ALU, divider, forwarding; SVA in the `*_sva.sv` file.
- Traps: EX does not trap a misaligned load, store or LR/SC/AMO*. The memory stage reports a misaligned atomic after translation: access fault (5 for LR, 7 for SC/AMO*) on an accessible page and when the first page denies the access, address-misaligned (4, 6) on a page fault and past the end of an accessible page. Only a misaligned RV32 FLD/FSD traps in EX (4, 6). The memory stage reports a data fault with `DataExcM` / `DataExcCauseM` / `DataTvalM`, which the predictor uses as the CSR `mtval`.
- C extension: `PCE = PCPlus4E - (IsCompressedE ? 2 : 4)`; a taken branch/jump target with bit 1 set is legal (IALIGN = 16); `IsCompressedM` follows EX/MEM.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
