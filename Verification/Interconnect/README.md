# Verification/Interconnect

Environments for the SoC interconnect (B7).

- `Bus/`: AXI master env (`bus_`) around `axi_decoder`, `boot_rom` and `axi_apb_bridge`, with a sparse DRAM and APB register models as testbench stand-ins.
- Spec: `Documentation/Notes/blocks/B7.md`; coverage: `Verification/COVERAGE_README.md`.
Source order: `files.f` (read with `-F`).
