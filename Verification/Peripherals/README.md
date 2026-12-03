# Verification/Peripherals

One UVM environment per APB peripheral of the SoC, each with a frontdoor RAL through `Verification/Protocol/apb_reg_adapter_pkg.sv`.

- `Clint/`: ACLINT MSWI + MTIMER (`clint_top`).
- `Plic/`: platform-level interrupt controller (`plic_top`).
- `Uart/`: the 16550 UART (`uart_top`). The test finisher has no unit env: the SoC tests check it.

Source order: `files.f` (read with `-F`).
