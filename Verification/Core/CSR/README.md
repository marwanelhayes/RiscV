# Verification/Core/CSR

UVM environment for `Design/Core/Csr/csr_file.sv`.

- Top: `csr_top.sv` (run with `Scripts/regress.sh -t csr_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Checks: predictor plus scoreboard; CSR RAL and trap checks; SVA in the `*_sva.sv` file.
- Spec: `Documentation/Spec/linux/ISA_ZICSR.md, PRIV_ARCH.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
