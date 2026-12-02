# Design/Peripherals

SoC peripherals (card `Documentation/Notes/blocks/B7.md`, W3/W4). The APB devices share one APB4 slave port (`PSel PEnable PWrite PAddr[OFF_W] PWData PStrb PRData PReady PSlvErr`, 32-bit data, no wait states); reads and read side effects happen in the access cycle (`PSel && PEnable`).

- `boot_rom.sv`: 4 KiB read-only AXI4 slave at 0x1000; five instructions (`csrr a0, mhartid`, `li a1, 0`, jump to 0x8000_0000), valid at both XLEN. Verified by `Verification/Interconnect/Bus/` (`bus_top`). Spec: `Documentation/Spec/linux/modules/BOOT_ROM_SOC_TOP.md`.
- `clint.sv`: ACLINT MSWI + MTIMER (`msip`, `mtimecmp`, `mtime`), outputs `MTimerIrq`, `MSoftIrq`, `MTime`. Verified by `Verification/Peripherals/Clint/` (`clint_top`). Spec: `Documentation/Spec/linux/modules/CLINT.md`.
- `plic.sv`: platform-level interrupt controller, 31 sources, 2 contexts (M and S of hart 0). Verified by `Verification/Peripherals/Plic/` (`plic_top`). Spec: `Documentation/Spec/linux/modules/PLIC.md`.
- `uart_16550.sv`: 16550 subset (reg-shift 0, byte registers addressed by `PAddr[2:0]`, 16-byte RX FIFO, DLAB, THRE interrupt rule); console pins `TxByte/TxValid/RxByte/RxValid`, `Irq` to PLIC source 10. Verified by `Verification/Peripherals/Uart/` (`uart_top`). Spec: `Documentation/Spec/linux/modules/UART_16550.md`.
- `sim_finisher.sv`: sifive,test0 finisher (`0x5555` pass, `0x3333` fail + code); checked by the SoC tests.

Source order: `files.f` (read with `-F`).
