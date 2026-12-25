# Verification/Soc

System bench of `Design/Soc/riscv_soc.sv`: directed assembly tests run on the whole SoC at the
QEMU-virt map, lock-stepped against the ISS and Spike.

- `soc_top.sv`: DUT `riscv_soc`; DRAM = `Verification/Protocol/axi_sparse_ram` behind `axi_random_stall` (image loaded at
  0x8000_0000); the pins of the shared agents; taps of the CLINT, PLIC and UART environments bound inside the chip;
  `commit_checker` bound with `MAP = VIRT_MAP` and the MMIO feed; `AXI_Assertions` on the core port and every decoder target
  port, `APB_Assertions` on every device port, `axi_arbiter_sva`, `soc_sva`.
- `rcc_sva.sv`, `rcc_top.sv`: SVA bench of `Design/Soc/rcc.sv` (no UVM env, `rcc_top` in `Scripts/regress.sh`): five RCCs
  (`PCLK_DIV` = 1, 2, 3, 7, 8) under random reset pulses off the clock edges; asserts and covers on the reset release latency,
  `PClk` period and duty; a cover with no hit is a UVM error.
- `soc_env_pkg.sv`: the UVM environment, see the next section.
- `soc_sva.sv`: no bus request after an attribute fault, no atomic access on the uncached port, synchroniser delay of the
  external interrupt lines.
- `tests/`: `<name>.S` (+ optional `<name>.expect`, `<name>.rx`), `soc_test.h`, `link_soc.ld`. Walk programs:
  `soc_pte_walk` (extreme PTE PPN, ASID and VPN), `soc_addr_walk` (code and data at high DRAM addresses),
  `soc_apb_walk` (register bit patterns on PLIC, UART and finisher, 64-bit device access).
- Build: `python3 Program/build_tests.py --xlen <32|64> --soc [DIR] --out <dir>`; run: `Scripts/regress.sh -S`.

## UVM environment

| Component | Role |
|---|---|
| `clk`, `line`, `mem` (active agents) | reset and `rtc_i`; UART bytes; stall rate and error window of the DRAM |
| `dram`, `core_irq` (passive agents) | coverage of the DRAM port and of the four interrupt lines of the core |
| `clint`, `plic`, `uart` | the block environments of `Verification/Peripherals`, passive: their models check every register access in the chip |
| `soc_interface`, `soc_monitor` | turn commits, interrupt levels, transmitted bytes, reset and the finisher into `soc_item` events |
| `soc_predictor` | takes the outputs of the three device models and expects the same level changes at the core and the PLIC source, and the same bytes at the pins |
| `soc_scoreboard` | compares the events of each kind in order; reset drops the events in flight |
| `soc_subscriber` | coverage of the memory map, faults, interrupts, modes, finisher and reset |
| `soc_console` | UART log, `.expect` text and the trigger strings of a system run |
| `soc_vsequencer` | one handle per active agent and the console |

One test class starts each virtual sequence; `Scripts/regress.sh -S` picks the test by the program:

| Test | Virtual sequence | Program | Stimulus |
|---|---|---|---|
| `soc_test` | `soc_vseq` | every other program | the bytes of `<name>.rx` |
| `soc_irq_test` | `soc_irq_vseq` | `soc_traffic` | random received bytes under timer, software and external interrupts |
| `soc_overflow_test` | `soc_overflow_vseq` | `soc_traffic` | bursts longer than the receive FIFO |
| `soc_reset_test` | `soc_reset_vseq` | `soc_traffic` | resets at random times, off the clock edge |
| `soc_stall_test` | `soc_stall_vseq` | `soc_traffic` | random DRAM stall rates |
| `soc_mix_test` | `soc_mix_vseq` | `soc_traffic` | bursts, stalls and resets together |
| `soc_error_test` | `soc_wberr_vseq`, which runs `soc_error_vseq` first | `soc_dram_error` | one DRAM page answers with SLVERR and DECERR in turn, then the window follows the marks of the program so that write-backs fail (no lock-step: the models have no bus errors) |
| `soc_fail_test` | `soc_vseq` | `soc_finish_fail` | the program must end with fail code 0x2A |

`+DIRECTED=<name>` prints `DIRECTED <name>` when the program passes. The architectural certification tests (`Scripts/regress.sh -E`)
use it: each program reports its group, for example `act_M`.

A program that runs under a reset sequence writes all of its memory before it reads it: the reference models keep stores
that a reset took out of the data cache.

## System runs (boot_soc.sh)

`Scripts/boot_soc.sh <questa|verilator> <image.bin> [--xlen 32] [--rx FILE] [--done STR] [--expect FILE]... [--cosim]
[--max-cycles N] [--out DIR] [--seed N]` runs a raw image loaded at 0x8000_0000 (OpenSBI + kernel, a test payload) on
the whole SoC: `build_tests.py --image` writes `DIR/prog` (`binary1.txt`, `program_info.txt`, `image.hex`), the simulator
runs with the plusargs below, `Program/check_expect.py` matches `DIR/uart.log` against the `--expect` files, and the last
line is `BOOT_SOC PASS|FAIL <mode> cycles=<n> minstret=<n> wall=<s>s` (exit 0 only on PASS). All plusargs are off by
default: without `+IMAGE` the bench behaves as for the directed suite. With `+IMAGE` only the agents and the console are built,
not the device environments.

| Plusarg | Meaning |
|---|---|
| `+IMAGE=<file>` | system run; `<file>` = one XLEN-bit little-endian word per line ($readmemh), word 0 at 0x8000_0000, up to 64 MiB |
| `+UART_LOG=<file>` | TX bytes (default `uart.log`), flushed at every newline |
| `+UART_RX=<file>` | with `+IMAGE`: the file's bytes raw, one per `+UART_RX_GAP` clocks (default 20000), starting once TX has printed `+UART_RX_AFTER` (default `# `). Without `+IMAGE`: the directed-test `<delay> <hex byte>` format above |
| `+UART_DONE=<str>` | the run ends as a PASS candidate when TX ends with `<str>` (no finisher write is then required of the ISS) |
| `+MAX_CYCLES=<n>` | timeout in clocks after reset release (default 500000): a FAIL |
| `+RTC_RATIO=<n>` | clocks in one period of `rtc_i` (default 4); `regress.sh` gives 100 to `soc_trap_matrix`, so that two reads of `time` can return the same value |
| `+NO_COSIM` | `commit_checker` off (no ISS, no Spike, no check); without it the lock-step runs as in the directed suite (Spike with `+SPIKE` and `-sv_lib`) |

Heartbeat every 2^24 clocks: `[hb] cycle <n> minstret <n> pc <hex> priv <n>` (`Minstret`, `PCM`, `PrivMode` of the core).
The run ends on the finisher write (PASS iff `SimPass`), on `+UART_DONE` (PASS) or on `+MAX_CYCLES` (FAIL) and prints
`SOC RESULT PASS|FAIL reason=<finisher|uart_done|max_cycles> cycles=<n> minstret=<n>`; PASS also needs 0 UVM errors.

Memory: with `+IMAGE`, `axi_sparse_ram` holds the whole DRAM (64 MiB) as one dense array of bus words filled by
`$readmemh`; the sparse byte tree (one node per byte) is used only outside that window and by the directed tests. The ISS
loads `binary1.txt` keeping only nonzero bytes. The ISS, Spike and the DRAM model all see the same image.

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
   with `code` 1..0xFFFF (other values, other offsets and stores of less than a word are ignored by the device). Macros `SOC_PASS` and `SOC_FAIL(code)`
   (clobber `t5`, `t6`, then spin). Lock-step stops at the commit of that store; a self-loop does **not** end a
   SoC test (it may be used to wait for an interrupt).
4. **Pass** = the finisher reports pass (`SimPass` with `SimCode` = 0) **and** the UART TX stream equals `<name>.expect` byte for byte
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
