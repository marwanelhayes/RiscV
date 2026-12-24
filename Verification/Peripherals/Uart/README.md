# Verification/Peripherals/Uart

UVM environment for `Design/Peripherals/uart_16550.sv` (APB4 16550 subset).

- Top: `uart_top.sv` (run with `Scripts/regress.sh -t uart_top`, or `Scripts/sim_uart.do`); packages follow the house layout plus `uart_ral_pkg.sv` (register model).
- Stimulus: `uart_vseq`, `uart_drain_vseq` and `uart_directed_vseq` on the shared APB, UART line and clock agents. The monitor samples every clock. Transfer kinds `K_*` in `uart_item_pkg.sv`.
- Checks: cycle-accurate predictor (never from the RTL) and scoreboard, plus the byte-stream check (every THR byte once on `TxByte`, every injected RX byte read once from RBR in order); SVA in `uart_sva.sv`.
- Directed groups (`uart_directed_vseq`, each logs `DIRECTED <name>`): THRE re-arm, register values, FIFO overrun, `uart_fcr_clear`, `uart_fcr0_toggle`, `uart_single_register` (FCR0 = 0 overwrite, pop and push in one cycle), `uart_mcr_reserved`, `uart_loopback_data`, `uart_loopback_modem`. A change bit set in the cycle of an MSR read cannot be produced over APB and has no test.
- RAL: frontdoor through `Verification/Protocol/apb_reg_adapter_pkg.sv`; `uvm_reg_hw_reset_seq`, `uvm_reg_access_seq`, `uvm_reg_bit_bash_seq` run in `pre_main`. MCR is 6 bits wide; RBR, IIR, LSR, MSR are left out of bit-bash and reset compare; DLAB banking is handled by `uart_byte_reg` pre-access hooks.
- Coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
