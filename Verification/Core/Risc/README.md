# Verification/Core/Risc

Full-core environment: the whole `riscv_processor` against the ISS and Spike.

- Top: `risc_top.sv` (tests `risc_test` for random programs, `risc_compliance_test` for riscv-tests); `commit_checker.sv` compares every commit with `Verification/Reference/riscv_iss_pkg.sv` and, with `+SPIKE`, Spike.
- Coverage: `commit_coverage_pkg.sv`, sampled by the commit checker on `risc_top` and `soc_top`: exceptions (mode x cause x target), pending interrupts (source x mode x delegation x outcome) and steps of `time`.
- Stimulus beside the program: `risc_vseq` drives random interrupt pulses with the shared interrupt and clock agents (not in the compliance test).
- `*_wr.sv`: passive wrappers bound into each stage, the FPU and the CSR file.
- Run: `Scripts/regress.sh -t risc_top [-c]`.
Source order: `files.f` (read with `-F`).
