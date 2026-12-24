# Design/Interconnect

AXI address decoding and the AXI to APB bridge of the SoC.

- `axi_decoder.sv`: one AXI4 slave port, master ports to DRAM (`Dram*`), boot ROM (`Rom*`), the CLINT bridge (`Clint*`) and the I/O bridge (`Apb*`); holes answered with DECERR. One transaction at a time (the core issues one); write data offered between WLAST and B waits for its own address.
- `axi_apb_bridge.sv`: asynchronous AXI4 (`clk`, `rst`) to APB4 (`PClk`, `PRst`) bridge for a device list (`NDEV`, `DEV_BASE`, `DEV_LOG2`), one `PSel` per device; 4-phase Req / Ack handshake through 2-flop synchronizers, payload held (multi-cycle path); RV64 beats split into two 32-bit transfers, low word first; no-device beats get DECERR and burst beats SLVERR, without an APB transfer.
- Spec: AMBA AXI4 and APB4; address constants in `Design/Common/shared_pkg.sv`.
- Verified by `Verification/Interconnect/Bus/` (`bus_top`).
Source order: `files.f` (read with `-F`).
