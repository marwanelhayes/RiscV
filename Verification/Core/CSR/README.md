# Verification/Core/CSR

UVM environment for `Design/Core/Csr/csr_file.sv`.

- Top: `csr_top.sv` (run with `Scripts/regress.sh -t csr_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Stimulus: `csr_vseq` runs random operations beside random interrupt lines from the shared interrupt agent; `csr_directed_vseq` follows with every line low.
- Checks: predictor plus scoreboard; CSR RAL and trap checks; SVA in the `*_sva.sv` file.
- C extension: `misa.C` is set; `mepc`/`sepc` clear only bit 0 (IALIGN = 16), so bit 1 is writable and trap PCs may have it set (Priv §3.1.14).
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
