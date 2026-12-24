# Verification/Peripherals

One UVM environment per APB peripheral of the SoC, each with a frontdoor RAL through `Verification/Protocol/apb_reg_adapter_pkg.sv`.

- `Clint/`: ACLINT MSWI + MTIMER (`clint_top`).
- `Plic/`: platform-level interrupt controller (`plic_top`).
- `Uart/`: the 16550 UART (`uart_top`). The test finisher has no unit env: the SoC tests check it.

`periph_env_pkg.sv`: base environment of the three, with the active clock and APB agents of `Verification/Protocol/`. Each
`*_interface.sv` is a passive tap bound into the DUT; the shared agents drive all inputs.

Source order: `files.f` (read with `-F`).
