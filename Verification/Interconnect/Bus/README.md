# Verification/Interconnect/Bus

UVM environment for `Design/Interconnect/axi_decoder.sv`, `axi_apb_bridge.sv` and `Design/Peripherals/boot_rom.sv`.

- Top: `bus_top.sv` (run with `Scripts/regress.sh -t bus_top`); packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test). One item = one AXI transaction; the driver issues one at a time, like the core.
- DUT: decoder + ROM + bridge; testbench models: `axi_sparse_ram` (DRAM), `bus_apb_model` x 4 (device register files with wait states), `axi_random_stall` shims.
- Checks: predictor (address map from the card) plus scoreboard on responses, read data and APB transfers; `AXI_Assertions`, `APB_Assertions`, `bus_sva`.
- Spec: `Documentation/Notes/blocks/B7.md`; plan: `Verification/VPLAN.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
