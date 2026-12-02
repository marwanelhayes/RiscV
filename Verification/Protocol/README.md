# Verification/Protocol

AXI protocol checking and stimulus helpers.

- `AXI_Assertions.sv`: channel rules on the instruction and data master ports. `axi_interface.sv`: AXI interface. `axi_random_stall.sv`: random ready/valid stalls. `APB_Assertions.sv`: APB4 rules on one device port. `axi_sparse_ram.sv`: sparse AXI4 slave memory (TB only).
- Spec: Documentation/Spec/AXI spec.pdf, `Documentation/Spec/linux/modules/AXI_INTERCONNECT_MEMORY_MAP.md`.
- Used by `Core/Risc/` (`risc_top`) and `Core/Memory/` (`mem_top`).
Source order: `files.f` (read with `-F`).
