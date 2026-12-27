# Design

RTL of the RV32/RV64 five-stage core (`riscv_processor`) and the bench memories.

- `Common/`: shared package and muxes. `Core/`: processor top and its units. `Models/`: bench memories (not synthesised into an SoC). `Ddr5/`: DDR5 memory controller (`ddr5_ctrl`), not yet part of the SoC.
- `files.f` lists the leaf lists in compile order (`shared_pkg` first); consumers read it with `-F`.
- Verified by the UVM environments under `Verification/Core/`; the full core by `risc_top`.
- Lint and synthesis gates: `Scripts/synth.sh` (Yosys + slang), `lint_rtl.sh`.
