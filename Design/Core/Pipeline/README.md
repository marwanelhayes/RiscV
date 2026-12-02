# Design/Core/Pipeline

The five pipeline stages and their control, ALU and register file.

- Stages: `fetch_stage`, `decode_stage`, `execute_stage`, `memory_stage`, `wb_stage`; `hazard_unit` (stall, flush, forwarding).
- Control: `risc_control_unit`, `opcode_decoder`, `alu_decoder`. Datapath: `risc_alu`, `risc_reg_file`, `pc_adder`, `non_restoring_divider`.
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md`, `ISA_M.md`, `ISA_A.md`, `ISA_ZIFENCEI.md`.
- Verified by `Verification/Core/{Fetch,Decode,Execute,Memory,WriteBack,Hazard}` (one `*_top` each) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
