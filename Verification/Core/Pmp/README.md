# Verification/Core/Pmp

UVM environment for `Design/Core/Mmu/pmp.sv`.

- Top: `pmp_top.sv` (run with `Scripts/regress.sh -t pmp_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; PMP match and permission checks; SVA in the `*_sva.sv` file.
- Access shape: `ExtraGrains` (0-2) is the number of four-byte granules after the first one; the lowest entry touching any granule must contain all of them (Priv §3.7.1.3). The SVA exposes `Winner`, `Partial` and `MidOutside` for the coverage subscriber.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
