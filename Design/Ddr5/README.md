# Design/Ddr5

DDR5 memory controller for one x16 16 Gb device at 3200 MT/s: AXI4 Subordinate, APB registers and a DFI-style PHY port. It is not instantiated in the SoC yet.

- `ddr5_ctrl.sv`: top, instances and wires only. Parameters `DATA_WIDTH` (32 or 64) and `ID_WIDTH` (1 to 16).
- `ddr5_axi.sv` (`clk`): address generation, 32-byte write blocks, read requests with four credits, responses.
- `ddr5_regs.sv` (`PClk`): start, refresh rate, timing values and status.
- `ddr5_init.sv`, `ddr5_refresh.sv`, `ddr5_sched.sv`, `ddr5_dfi.sv` (`DfiClk`, 400 MHz): initialization and training handshake, refresh interval, bank times and commands, command encoding and data path.
- `ddr5_fifo.sv`: queue between two clocks (`ReqFifo`, `RspFifo`). `ddr5_sync.sv`: two flip-flops for one asynchronous bit. `ddr5_pkg.sv`: command, timing and request types.
- `clk`, `PClk` and `DfiClk` are unrelated. `rst` is active low and asynchronous; the controller releases it in step with each clock.
- One request at a time, closed page, all-bank refresh. Requests are served in queue order.
- Software writes the timing registers and Start, then waits for Ready in STATUS. Transactions before that get SLVERR.

Verified by `Verification/Ddr5/` (`ddr5_top`). Source order: `files.f` (read with `-F`).
