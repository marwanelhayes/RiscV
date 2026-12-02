# Design

RTL of the RV32/RV64 five-stage core (`riscv_processor`) and the bench memories.

- `Common/`: shared package and muxes. `Core/`: processor top and its units. `Models/`: bench memories (not synthesised into an SoC).
- `files.f` lists the leaf lists in compile order (`shared_pkg` first); consumers read it with `-F`.
- Spec: `Documentation/Spec/linux/` (ISA_*.md, PRIV_ARCH.md, MMU_SV32_SV39.md, PMP.md) and the block cards in `Documentation/Notes/blocks/`.
- Verified by the UVM environments under `Verification/Core/`; the full core by `risc_top`.
- Lint and synthesis gates: `Scripts/synth.sh` (Yosys + slang), `lint_rtl.sh`.
