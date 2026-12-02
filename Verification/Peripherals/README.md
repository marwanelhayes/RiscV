# Verification/Peripherals

One UVM environment per APB peripheral of the SoC (card `Documentation/Notes/blocks/B7.md`, W3), each with a frontdoor RAL through `Verification/Protocol/apb_reg_adapter_pkg.sv`.

- `Clint/`: ACLINT MSWI + MTIMER (`clint_top`).
- `Plic/`: platform-level interrupt controller (`plic_top`).
- `Uart/`: the 16550 UART (`uart_top`). The test finisher has no unit env: the SoC tests check it.
- Spec: `Documentation/Spec/linux/modules/`.

Source order: `files.f` (read with `-F`).
