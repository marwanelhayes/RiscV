# Design/Models

Bench memories used by the unit environments and `risc_top`; not part of an SoC.

- `risc_instruction_memory.sv`: instruction ROM loaded from a program image.
- `risc_data_memory.sv`: data RAM. `risc_mem.sv`: single-port memory cell used by the register files.
- Spec: none (behavioural models); plan in `Documentation/Notes/blocks/B7.md`.
- Verified by `Verification/Core/Fetch/` (RAL ROM check) and `Verification/Core/Memory/` (RAL data RAM check).
Source order: `files.f` (read with `-F`).
