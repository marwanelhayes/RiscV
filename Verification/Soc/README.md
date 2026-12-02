# Verification/Soc

System bench of `Design/Soc/riscv_soc.sv` (card B7 W6): directed assembly tests run on the whole SoC at the
QEMU-virt map, lock-stepped against the ISS and Spike.

- `soc_top.sv`: DUT `riscv_soc`, DRAM = `Verification/Protocol/axi_sparse_ram` (image loaded at 0x8000_0000),
  UART TX writer (`uart.log` in the sim directory), UART RX injection from `+UART_RX=<file>`, `commit_checker`
  bound with `MAP = VIRT_MAP` and the MMIO feed, `AXI_Assertions` on the core port and every decoder target port,
  `APB_Assertions` on every device port, `axi_arbiter_sva`.
- `soc_interface.sv`, `soc_test_pkg.sv`: reset, end of test, `.expect` compare.
- `tests/`: `<name>.S` (+ optional `<name>.expect`, `<name>.rx`), `soc_test.h`, `link_soc.ld`.
- Build: `python3 Program/build_tests.py --xlen <32|64> --soc [DIR] --out <dir>`; run: `Scripts/regress.sh -S`.
- Spec: `Documentation/Spec/linux/modules/BOOT_ROM_SOC_TOP.md`, `AXI_INTERCONNECT_MEMORY_MAP.md`, `CLINT.md`, `PLIC.md`, `UART_16550.md`.

## Test contract

1. **Source.** `tests/<name>.S`, preprocessed assembly (`#include "soc_test.h"`, `#if __riscv_xlen == 64` allowed),
   valid at XLEN 32 and 64. Assembled with `-march=rv32g -mabi=ilp32` / `-march=rv64g -mabi=lp64d`, `-nostdlib
   -nostartfiles -static -mcmodel=medany`, linked with `tests/link_soc.ld`. Use only what the core implements:
   RV32I/RV64I, M, A, Zicsr, Zifencei, the F subset without FP loads/stores (the ISS does not model `flw`/`fsw`),
   no C, no misaligned accesses.
2. **Entry.** Global `_start`, first in section `.text.init`, linked at **0x8000_0000**. Reset runs the boot ROM at
   0x1000, which jumps there in M-mode with `a0 = mhartid = 0`, `a1 = 0`, `t0 = 0x8000_0000`; every other register
   and CSR has its reset value. Traps, `mtvec`, delegation and modes are the test's job.
3. **End.** One 32-bit `sw` to the finisher at **0x0010_0000**: `0x5555` = pass, `(code << 16) | 0x3333` = fail
   with `code` 1..0xFFFF (other values are ignored by the device). Macros `SOC_PASS` and `SOC_FAIL(code)`
   (clobber `t5`, `t6`, then spin). Lock-step stops at the commit of that store; a self-loop does **not** end a
   SoC test (it may be used to wait for an interrupt).
4. **Pass** = the finisher reports pass (`SimPass`) **and** the UART TX stream equals `<name>.expect` byte for byte
   (when that file exists; no newline translation, a trailing newline in the file must be printed) **and** 0 UVM
   errors (ISS_CHK, SPIKE_CHK, SVA, ...). No finisher write within the budget (default 500 000 clocks after reset,
   `+SOC_TIMEOUT=<n>`) is a failure.
5. **RX injection.** Optional `<name>.rx`: one byte per line, `<delay> <byte>`: wait `<delay>` clocks (decimal)
   after the previous byte (the first after reset release), then present `<byte>` (hex, e.g. `41`) on the UART
   RX input for one clock. Blank lines and `#` comments are ignored. The UART drops a byte when its 16-byte FIFO is full.
6. **Lock-step.** Every committed instruction is checked against the ISS and Spike. MMIO loads take the value
   the DUT read (the MMIO feed), so a device's value is checked only through what the program does with it; an
   access to an I/O address that is not a device (hole) is an access fault; `mtime` reads through the `time` CSR
   use the CLINT time latched when the instruction entered M. MTIP/MSIP come from the CLINT, MEIP/SEIP from the
   PLIC (context 0 / 1); the bench drives no interrupt line.
7. **Device access sizes.** Finisher: `sw`. CLINT: `lw`/`sw` (RV64 also `ld`/`sd`). PLIC: `lw`/`sw`. UART: byte
   accesses at offsets 0..7.
8. **Program directory** (written by `build_tests.py --soc`): `binary1.txt` (image from 0x8000_0000, one 32-bit
   word per line), `program_info.txt`, `uart.expect` (copy of `<name>.expect`), `uart.rx` (copy of `<name>.rx`).
