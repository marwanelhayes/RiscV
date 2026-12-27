# Verification

UVM environments, reference models and protocol checkers for the core.

- `Common/`, `Protocol/`, `Reference/`: shared code. `Core/<Unit>/`: one environment per unit and the full-core env.
- `files.f` lists the leaf lists in compile order; `Scripts/compile.do` reads it with `-F`.
- Plan: `VPLAN.md`; coverage: `COVERAGE_README.md`. Run with `Scripts/regress.sh`.
- Each `Core/<Unit>` is verified by its own `*_top`; `Core/Risc/risc_top` checks the whole core.
- `Soc/soc_top` runs the directed SoC tests on `Design/Soc/riscv_soc` (QEMU-virt map, ISS + Spike lock-step).
- `Ddr5/`: the test bench of the DDR5 controller (`ddr5_top`, `ddr5_trace_top`).
