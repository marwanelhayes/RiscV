# Verification/Peripherals/Uart

UVM environment for `Design/Peripherals/uart_16550.sv` (APB4 16550 subset).

- Top: `uart_top.sv` (run with `Scripts/regress.sh -t uart_top`, or `Scripts/sim_uart.do`); packages follow the house layout plus `uart_ral_pkg.sv` (register model).
- Driver is an APB master (setup + access phases) and injects RX bytes; the monitor samples every clock. Stimulus kinds `K_*` in `uart_item_pkg.sv`.
- Checks: cycle-accurate predictor (from the card, never the RTL) and scoreboard, plus the byte-stream check (every THR byte once on `TxByte`, every injected RX byte read once from RBR in order); SVA in `uart_sva.sv`.
- RAL: frontdoor through `Verification/Protocol/apb_reg_adapter_pkg.sv`; `uvm_reg_hw_reset_seq`, `uvm_reg_access_seq`, `uvm_reg_bit_bash_seq` run in `pre_main`. RBR, IIR, LSR, MSR are left out of bit-bash and reset compare by the card (B7, W3 "Unit envs"); DLAB banking is handled by `uart_byte_reg` pre-access hooks.
- Spec: `Documentation/Spec/linux/modules/UART_16550.md`, card `Documentation/Notes/blocks/B7.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
