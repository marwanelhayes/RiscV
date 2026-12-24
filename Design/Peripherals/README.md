# Design/Peripherals

SoC peripherals. The APB devices share one APB4 slave port (`PSel PEnable PWrite PAddr[OFF_W] PWData PStrb PRData PReady PSlvErr`, 32-bit data, no wait states); reads and read side effects happen in the access cycle (`PSel && PEnable`).

- `boot_rom.sv`: 4 KiB read-only AXI4 slave at 0x1000 (FIXED, INCR and WRAP bursts); five instructions (`csrr a0, mhartid`, `li a1, 0`, jump to 0x8000_0000), valid at both XLEN. Verified by `Verification/Interconnect/Bus/` (`bus_top`).
- The CLINT accepts a registered `rtc_i` no faster than ACLK/4. Each level lasts at least two ACLK cycles. The synchronized rising edge increments the timer unless a time write commits that cycle.
- CLINT offsets are 0x0000 for msip, 0x4000 for mtimecmp and 0xBFF8 for mtime. Unmapped offsets read zero and ignore writes. Each timer register supports separate 32-bit halves. With PSplit asserted the low read snapshots the upper time word, and a split write commits all strobed bytes together on the high transfer.
- `clint.sv`: ACLINT MSWI + MTIMER (`msip`, `mtimecmp`, `mtime`), outputs `MTimerIrq`, `MSoftIrq`, `MTime`. Verified by `Verification/Peripherals/Clint/` (`clint_top`).
- `plic.sv`: platform-level interrupt controller, 31 sources, 2 contexts (M and S of hart 0). Verified by `Verification/Peripherals/Plic/` (`plic_top`).
- `uart_16550.sv`: 16550 subset (reg-shift 0, byte registers addressed by `PAddr[2:0]`, 16-byte RX FIFO with FCR0 = 1 and one receive register with FCR0 = 0, FIFO clear, loopback with modem status and its interrupt, DLAB, THRE interrupt rule); console pins `TxByte/TxValid/RxByte/RxValid`, `Irq` to PLIC source 10. Verified by `Verification/Peripherals/Uart/` (`uart_top`).
- `sim_finisher.sv`: sifive,test0 finisher (`0x5555` pass, `0x3333` fail + code); checked by the SoC tests.

Source order: `files.f` (read with `-F`).
