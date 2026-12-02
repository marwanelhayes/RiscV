# Verification/Core/Risc

Full-core environment: the whole `riscv_processor` against the ISS and Spike.

- Top: `risc_top.sv` (tests `risc_test` for random programs, `risc_compliance_test` for riscv-tests); `commit_checker.sv` compares every commit with `Verification/Reference/riscv_iss_pkg.sv` and, with `+SPIKE`, Spike.
- `*_wr.sv`: passive wrappers bound into each stage, the FPU and the CSR file.
- Spec: `Documentation/Spec/linux/PRIV_ARCH.md`, `ISA_*.md`; programs from `Program/riscv_testcase_generator.py` and `Program/build_tests.py`.
- Run: `Scripts/regress.sh -t risc_top [-c]`.
Source order: `files.f` (read with `-F`).
