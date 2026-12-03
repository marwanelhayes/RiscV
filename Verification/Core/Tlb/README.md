# Verification/Core/Tlb

UVM environment for `Design/Core/Mmu/tlb.sv`.

- Top: `tlb_top.sv` (run with `Scripts/regress.sh -t tlb_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; translation checked against `vm_ref_pkg`; SVA in the `*_sva.sv` file.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
