# Verification/Core

One UVM environment per unit of the core, plus the full-core environment.

- `Fetch`, `Decode`, `Execute`, `Memory`, `WriteBack`, `Hazard`, `CSR`, `FPU`, `Tlb`, `Ptw`, `Pmp`: unit environments, each with its own `*_top`.
- `Risc`: full processor with ISS and Spike lock-step and the riscv-tests compliance run. `Compliance`: directed `.S` programs and linker scripts.
- Every environment follows the same package layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test, top).
- Spec: `Documentation/Spec/linux/`; plan in `Verification/VPLAN.md`.
Source order: `files.f` (read with `-F`).
