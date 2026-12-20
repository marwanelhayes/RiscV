# Clock domains: core, CLINT and SoC top

Date: 2026-12-18. Scope: how many clocks the core plus CLINT use, and how many clocks enter `riscv_soc`.

## 1. Answer

| Item | Today | Recommended |
|------|-------|-------------|
| Core + CLINT clocks | 1 (ACLK = `clk`) | 1 clock domain (ACLK) plus 1 slow timebase input `rtc_i` that is only sampled in ACLK (2 inputs, 1 domain with state) |
| `riscv_soc` clock inputs | 1 (`clk`) | 2 (`clk`, `rtc_i`); 3 when a debug module adds `tck` |
| Derived inside | PCLK (rcc) | PCLK (rcc), unchanged |
| Resets entering | 1 (`rst`) | 1 (`rst`); `tck` gets its own reset with the debug module |

Short form: keep core + CLINT + bus on one clock. Take `mtime` ticks from an independent timebase pin through a synchronizer. Keep PCLK and UART clocking derived inside.

## 2. Current design (verified in the repository)

| Fact | Source file |
|------|-------------|
| One `clk` and one `rst` enter the top. | `Design/Soc/riscv_soc.sv` ports `clk`, `rst` (lines 77-78) |
| `rcc` makes `PClk = clk / PCLK_DIV`, `ARst`, `PRst` (reset sync: async assert, sync release, 2 flops). | `Design/Soc/rcc.sv` |
| ACLK: core, decoder, boot ROM, CLINT, AXI side of both bridges. PCLK: APB side of `ApbBridge`, finisher, PLIC, UART. | `Design/Soc/riscv_soc.sv` header |
| `ClintBridge` runs with `PClk = clk`, `PRst = ARst`. No crossing for the CLINT. | `Design/Soc/riscv_soc.sv` ~line 576 |
| `mtime` increments every `TIMEBASE_DIV` ACLK cycles (`SOC_TIMEBASE_DIV = 1`). DT `timebase-frequency` = `clk / TIMEBASE_DIV`. | `Design/Peripherals/clint.sv` `gen_div`; `Design/Common/shared_pkg.sv` line 498 |
| `time`/`timeh` read `MTime` directly. Sstc: `StimecmpHit = (MTime >= Stimecmp)`. | `Design/Core/Csr/csr_file.sv` lines 269, 388 |
| PLIC `MExtIrq`/`SExtIrq` cross PCLK to ACLK through 2-flop synchronizers. | `Design/Soc/riscv_soc.sv` ~line 701 |
| AXI to APB bridge: 4-phase req/ack, two clock/reset pairs. | `Design/Interconnect/axi_apb_bridge.sv` |
| No clock gating exists. `WFI` is a decode flag only. | grep of `Design/Core` for WFI |

## 3. Must `mtime` use a clock independent of the core clock?

### 3.1 What the specifications say

| Source | Statement | Meaning for this design |
|--------|-----------|-------------------------|
| Priv spec, "Machine Timer (`mtime` and `mtimecmp`) Registers" (section 3.2.1 in the ratified volume; number unverified), `src/priv/machine.adoc` lines 2509-2560 | `mtime` "must increment at constant frequency" and the platform "must provide a mechanism for determining the period of an `mtime` tick". | The requirement is constant frequency, not a separate clock. |
| Same note | The timer uses wall-clock time, not a cycle counter, to support "highly variable clock frequency ... (DVFS)". The RTC is "usually only one in a system located in a different frequency/voltage domain ... accesses ... incur ... clock-domain crossing". | Independent clock is the norm when the core clock varies. |
| Same note, last line | "Simple fixed-frequency systems can use a single clock for both cycle counting and wall-clock time." | One clock is legal while `clk` is fixed. |
| ACLINT spec, `riscv-aclint.adoc` lines 138, 196 | MTIMER has "a single fixed-frequency monotonic time counter"; MTIME counts "cycles ... based on a fixed reference frequency". | Same: fixed reference. |
| ACLINT spec, lines 215-240 | Platforms may clock-gate or power off a topology group including the MTIMER. All MTIME registers "should have the same input clock"; after a stop and restart, software re-synchronizes MTIME. | Gating that stops `mtime` is allowed but needs software resynchronization. For gating or WFI clock stop, `mtime` must stay in an always-on clock. |
| Devicetree Specification, `/cpus` `timebase-frequency` (`source/chapter3-devicenodes.rst` line 626) | Frequency at which the timebase is updated, in Hz (u32 or u64). | Tells software the `mtime` rate. It must equal the real tick rate. |
| Linux `arch/riscv/kernel/time.c` lines 29-33 | Kernel panics without `timebase-frequency` and uses it as `riscv_timebase`. | The DT value is mandatory for Linux. |
| OpenSBI `lib/utils/timer/aclint_mtimer.c` lines 198, 276 | Uses `mtime_freq` as timer frequency and checks that all MTIMERs share it. | Platform data must carry the tick frequency. |

Result: the specifications do not force an independent clock. They require a constant tick rate. An independent clock becomes necessary once the core clock changes (DVFS) or stops (gating, WFI clock stop).

### 3.2 What real designs do

| Design | Behavior | Source |
|--------|----------|--------|
| Rocket Chip (SiFive) | CLINT keeps `time` in the bus clock domain and increments it on an `rtcTick` Bool input. `trait HasRTCModuleImp` generates that tick with a counter that divides the bus clock by `busFreq / DTSTimebase`. The tick is a module IO, so an external RTC can drive it. | `CLINT.scala` lines 68-72, 105-115; `RTC.scala` lines 16-31 |
| CVA6 (OpenHW) | CLINT has input `rtc_i` ("usually 32.768 kHz"). A 2-stage synchronizer plus rising-edge detect (`clint_sync_wedge`) in the core clock makes a one-cycle `increase_timer`. `mtime_q` is a core-clock register. | `corev_apu/clint/clint.sv` lines 33, 189-196, 230-283 |
| CVA6 FPGA top | `rtc` is a register toggled from a divided clock, then fed to `rtc_i`. | `corev_apu/fpga/src/ariane_xilinx.sv` lines 947-949, 970 |
| CORE-V Wally | `clint_apb` counts `MTIME <= MTIME + 1` on `PCLK`. No separate timebase. Single clock, fixed frequency. | `src/uncore/clint_apb.sv` lines 56, 77-84 |
| OpenTitan | `rv_timer` is on `io_div4` and has a prescaler to give a fixed tick "regardless of the system clock period" (firmware reprograms the prescaler when the clock changes). The separate `aon_timer` has its own `clk_aon_i` and `rst_aon_ni`. | `hw/top_earlgrey/data/top_earlgrey.hjson` lines 479-482, 775-779; `hw/ip/rv_timer/doc/theory_of_operation.md` |

Pattern: no mainstream core puts the `time` counter itself in a second asynchronous domain next to the core. Rocket and CVA6 keep the counter in the bus/core clock and bring in a tick. Only OpenTitan has a true always-on timer (`aon_timer`), and it is separate from the CPU timer.

## 4. Core plus CLINT: one clock or two?

Options:

| Option | Clocks | `mtime` constant under DVFS | `mtime` runs while ACLK stopped | CDC cost |
|--------|--------|-----------------------------|---------------------------------|----------|
| A. Today: divide `clk` | 1 | No (rate follows `clk`) | No | none |
| B. Rocket/CVA6: ACLK counter, tick from `rtc_i` through synchronizer | 1 domain + 1 sampled pin | Yes | No (counter in ACLK) | 1 bit, 2 flops + edge detect |
| C. Counter in an always-on RTC domain, snapshot read into ACLK | 2 domains | Yes | Yes | Gray or handshake 64-bit read path, compare in both domains |

Recommendation for this design: option B.

- Reason 1: the design has no DVFS and no clock gating today, so C is not needed. Rule: simplest correct solution.
- Reason 2: B costs about 3 flops and keeps `time`, `mtimecmp`, Sstc compare, and `MTimerIrq` in one domain. Spike-equivalent behavior is unchanged: no CDC on the `time` CSR path.
- Reason 3: B decouples `timebase-frequency` from `clk` and `PCLK_DIV`. DT, OpenSBI and Linux get a constant value when `clk` changes.
- Limit of B: if ACLK stops, `mtime` stops. Move to C only when WFI clock stop or power gating of the core is added. Then per ACLINT, software resynchronizes, or the counter moves to the always-on domain.
- Keep the current option A when only FPGA or simulation bring-up at a fixed `clk` matters. Option B is a drop-in if the bench drives `rtc_i = clk / N`.

CDC structure for B (as in CVA6):

1. `rtc_i`: single-bit, free-running, 50% duty not required.
2. 2-flop synchronizer in ACLK, then one more flop and `r_edge = q & ~q_prev`. Result: `Tick`, one ACLK cycle wide.
3. `Tick` replaces the `gen_div` `Tick` in `clint.sv`. The rest (increment, write-replaces-tick, compare) stays.
4. Constraint: `rtc_i` period must be at least 4 ACLK periods (two sampling flops plus edge detect, margin for jitter). Timebase = rising-edge frequency of `rtc_i`.
5. `rtc_i` needs no reset and no flops in its own domain, so it needs no reset synchronizer.
6. Software-visible effect: `time` lags the true tick by 2-3 ACLK cycles. This is a constant offset and does not change the tick rate.

Choice of tick rate: 32.768 kHz works but gives 30 us resolution to Linux hrtimers. Use a timebase in the MHz range (QEMU `virt` uses 10 MHz: `timebase-frequency = <10000000>`, unverified here) when the board has such a reference. Rule: `clk >= 4 * f_rtc`.

## 5. System top: which clocks enter `riscv_soc`

| Clock | Enters top? | Reason | Reset |
|-------|-------------|--------|-------|
| `clk` (core/bus reference, ACLK) | Yes | Source of ACLK. PCLK is derived from it. | `rst` (async, active low) to `rcc` |
| `rtc_i` (timebase) | Yes, when option B is built | Independent of `clk`. Sampled only, so it needs no reset. | none |
| PCLK | No. Derived in `rcc` | APB peripherals are slow. A synchronous divider (PCLK_DIV) avoids another external clock and needs no CDC constraint beyond the bridge. | `PRst` from `rcc` |
| UART reference | No | 16550 baud comes from the divisor latch and PCLK. Linux reads `clock-frequency` from DT. Add a pin only if the baud rate must stay fixed while `clk` changes. | `PRst` |
| JTAG `tck` | Not now. Yes when a debug module is added | `tck` is asynchronous to `clk` and always has its own domain. | own reset (`trst_n` or TAP state) plus a sync into ACLK |
| DRAM / AXI memory clock | No (DRAM port is on ACLK, bench-side) | The DRAM AXI port leaves the SoC on ACLK. A real memory controller adds its own CDC outside. | outside |

Resets: one external async `rst`, synchronized per domain in `rcc` (ARst, PRst). Do not distribute raw `rst` to a domain.

## 6. CDC table for the recommended set

| # | Signal | From | To | Width | Structure | Status |
|---|--------|------|----|-------|-----------|--------|
| 1 | `rst` | async | ARst, PRst | 1 | async assert, sync release, 2 flops per domain (`rcc`) | exists |
| 2 | AXI request/response to APB | ACLK | PCLK, PCLK | bus | 4-phase req/ack bridge (`ApbBridge`) | exists |
| 3 | CLINT bus access | ACLK | ACLK | bus | same-clock bridge, `PClk = clk` | exists |
| 4 | PLIC `MExtIrq`, `SExtIrq` | PCLK | ACLK | 2 levels | 2-flop synchronizers | exists |
| 5 | `rtc_i` to `Tick` | async | ACLK | 1 | 2-flop sync + rising-edge detect | new |
| 6 | `MTime` to core CSR, Sstc compare | ACLK | ACLK | 64 | none (same domain) | exists |
| 7 | JTAG DMI request/response | `tck` | ACLK | bus | handshake or async FIFO | future |

Rule check: PLIC outputs are level signals held until software clears them, so the 2-flop scheme is safe. The `Tick` pulse is generated after synchronization, so it is a single ACLK-cycle pulse and needs no further CDC.

## 7. Minimal RTL change

| File | Change |
|------|--------|
| `Design/Peripherals/clint.sv` | Remove `TIMEBASE_DIV` and `gen_div`/`gen_nodiv`. Add `input logic rtc_i`. Add 3 flops: `RtcMeta`, `RtcSync`, `RtcPrev` (ACLK, async reset). `Tick = RtcSync & ~RtcPrev`. Everything else unchanged. |
| `Design/Soc/riscv_soc.sv` | Add `input logic rtc_i`. Remove parameter `TIMEBASE_DIV`. Connect `.rtc_i(rtc_i)` on `Clint`. Update header comment (timebase pin). |
| `Design/Common/shared_pkg.sv` | Remove `SOC_TIMEBASE_DIV` (only the top reads `shared_pkg`). |
| `Design/Soc/rcc.sv` | No change. |
| `Design/Core/**` (`csr_file.sv`, pipeline) | No change. `MTime` stays an ACLK signal. |
| `Design/Interconnect/axi_apb_bridge.sv` | No change. |
| Bench, device tree | Bench drives `rtc_i` as `clk / N` (N = old `TIMEBASE_DIV`, N >= 4). DT `timebase-frequency` = `f(rtc_i)`. Old tests with `TIMEBASE_DIV = 1` need N >= 4, so the tick rate changes. Reload timer constants in tests. |

Not part of this change: `rtc` reset sync, second bridge, `mtime` read CDC.

## 8. Linux and OpenSBI interaction

| Item | Effect |
|------|--------|
| `time` CSR | Reads `MTime` in ACLK. Rate = `f(rtc_i)`. Linux converts with `timebase-frequency` (`arch/riscv/kernel/time.c`). The DT value must equal `f(rtc_i)` exactly. A wrong value skews wall time and timers. |
| Sstc (`stimecmp`, `menvcfg.STCE`) | The compare `MTime >= stimecmp` is in ACLK with `MTime`: no CDC. Sstc requires `time` to advance at the same constant rate, which option B holds. |
| OpenSBI | Reads timer frequency from DT. It programs `mtimecmp` through the CLINT when Sstc is absent or off. `mtimecmp` is an ACLK register, so no CDC. |
| `mtime` writes | Unchanged: a write replaces the tick of that cycle. |
| WFI | Not a clock stop today. If it becomes one, `mtime` stops under option B. Then change to option C, or stay out of clock stop in WFI. |
| Constant tick under DVFS | Holds because the tick count comes from `rtc_i`, not from `clk`. Timer interrupt latency in ACLK cycles varies; wall-time rate does not. |

## Sources

Checked (file read through `gh api` or raw fetch, 2026-12-18):

1. RISC-V Privileged ISA, Machine Timer Registers: https://github.com/riscv/riscv-isa-manual/blob/main/src/priv/machine.adoc (lines 2509-2560)
2. RISC-V Sstc: https://github.com/riscv/riscv-isa-manual/blob/main/src/priv/sstc.adoc
3. RISC-V ACLINT specification: https://github.com/riscv/riscv-aclint/blob/main/riscv-aclint.adoc (lines 138, 196, 215-240)
4. Devicetree Specification, `/cpus` properties: https://github.com/devicetree-org/devicetree-specification/blob/main/source/chapter3-devicenodes.rst (line 626)
5. Rocket Chip CLINT: https://github.com/chipsalliance/rocket-chip/blob/master/src/main/scala/devices/tilelink/CLINT.scala (lines 68-72, 105-115)
6. Rocket Chip RTC tick generator: https://github.com/chipsalliance/rocket-chip/blob/master/src/main/scala/subsystem/RTC.scala (lines 16-31)
7. CVA6 CLINT: https://github.com/openhwgroup/cva6/blob/master/corev_apu/clint/clint.sv (lines 33, 189-196, 230-283)
8. CVA6 FPGA top: https://github.com/openhwgroup/cva6/blob/master/corev_apu/fpga/src/ariane_xilinx.sv (lines 947-949, 970)
9. CORE-V Wally CLINT: https://github.com/openhwgroup/cvw/blob/main/src/uncore/clint_apb.sv (lines 56, 77-84)
10. OpenTitan top config: https://github.com/lowRISC/opentitan/blob/master/hw/top_earlgrey/data/top_earlgrey.hjson (lines 479-482, 775-779)
11. OpenTitan rv_timer theory of operation: https://github.com/lowRISC/opentitan/blob/master/hw/ip/rv_timer/doc/theory_of_operation.md
12. Linux RISC-V time: https://github.com/torvalds/linux/blob/master/arch/riscv/kernel/time.c (lines 29-33)
13. OpenSBI ACLINT MTIMER driver: https://github.com/riscv-software-src/opensbi/blob/master/lib/utils/timer/aclint_mtimer.c (lines 198, 276)
14. Clock domain crossing technique: Cummings, SNUG Boston 2008, "Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog" (cited in the repository; not re-fetched).

Not verified:

- Section number "3.2.1" of the Privileged spec (text verified, number not).
- Rocket `rtcToggle` name (the repository file shows `rtcTick` and `HasRTCModuleImp`; no `rtcToggle` found).
- Whether OpenSBI sets `menvcfg.STCE` automatically.
- QEMU `virt` 10 MHz timebase.
- Debug Spec DMI crossing details (design choice only).
