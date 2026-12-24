# Verification/Interconnect/Bus

UVM environment for `Design/Interconnect/axi_decoder.sv`, `axi_apb_bridge.sv` and `Design/Peripherals/boot_rom.sv`.

- Top: `bus_top.sv` (run with `Scripts/regress.sh -t bus_top`); packages follow the house layout (item, monitor, seq, scoreboard, subscriber, predictor, env, test). The shared AXI and clock agents drive the bench and four passive APB agents monitor the device ports. One item = one AXI transaction; the agent issues one at a time, like the core.
- DUT: decoder + ROM + two bridges (I/O devices on PCLK, CLINT with PCLK = ACLK); testbench models: `axi_sparse_ram` (DRAM), `bus_apb_model` x 4 (device register files with wait states), `axi_random_stall` shims. Two bench clocks: `+ACLK_NS`, `+PCLK_NS`, `+PCLK_PHASE_NS` (defaults 10, 37, 3; `regress.sh -K`); `+CLINT_PCLK_NS=<ns>` gives the CLINT bridge and its model their own clock (default: ACLK; suggested 37 with ACLK 10).
- Checks: predictor (SoC address map) plus scoreboard on responses, read data and APB transfers; `AXI_Assertions`, `APB_Assertions`, `bus_sva`.
- Directed groups (`bus_directed_vseq`) run after the random items; `decoder_window_probe` (two instances) checks 32 MiB and 128 MiB DRAM windows.
- Plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
