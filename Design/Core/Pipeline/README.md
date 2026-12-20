# Design/Core/Pipeline

The five pipeline stages and their control, ALU and register file.

- Stages: `fetch_stage`, `decode_stage`, `execute_stage`, `memory_stage`, `wb_stage`; `hazard_unit` (stall, flush, forwarding).
- Control: `risc_control_unit`, `opcode_decoder`, `alu_decoder`. Datapath: `risc_alu` (multiplier tree `wallace_tree`), `risc_reg_file` (storage `risc_mem`), `c_expander`, `non_restoring_divider`.
- Verified by `Verification/Core/{Fetch,Decode,Execute,Memory,WriteBack,Hazard}` (one `*_top` each) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
