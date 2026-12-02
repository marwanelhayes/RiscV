# Design/Interconnect

AXI address decoding and the AXI to APB bridge of the SoC (B7).

- `axi_decoder.sv`: one AXI4 slave port, master ports to DRAM (`Dram*`), boot ROM (`Rom*`) and the APB bridge (`Apb*`); holes answered with DECERR. One transaction at a time (the core issues one).
- `axi_apb_bridge.sv`: AXI4 single beats to APB4, one `PSel` per device (finisher, CLINT, PLIC, UART); RV64 beats split into two 32-bit transfers, low word first; no-device and burst beats get SLVERR.
- Spec: `Documentation/Notes/blocks/B7.md` (Address maps, W4), AMBA AXI4 and APB4; address constants in `Design/Common/shared_pkg.sv`.
- Verified by `Verification/Interconnect/Bus/` (`bus_top`).
Source order: `files.f` (read with `-F`).
