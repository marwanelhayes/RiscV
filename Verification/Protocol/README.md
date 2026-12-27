# Verification/Protocol

Reusable protocol agents, checks and models. No file here belongs to one block.

| Directory | Agent | Drives or monitors |
|---|---|---|
| `Clock/` | `clock_agent` | clock-synchronous and asynchronous reset, slow tick with a run-time ratio |
| `Apb/` | `apb_agent` | APB4 manager; passive on a device port |
| `Irq/` | `irq_agent` | up to 32 interrupt lines: levels, pulses, several at once, withdrawn |
| `UartLine/` | `uart_line_agent` | received bytes; monitors both directions |
| `Axi/` | `axi_agent` | AXI4 manager: delays, response stalls, a read beside a write; queued mode with IDs, WRAP and several open accesses |
| `Axi/axi_slave_*` | `axi_slave_agent` | AXI4 subordinate behaviour: stall rate of `axi_random_stall`, error window of `axi_sparse_ram` |

- Each directory holds the item, the interface and the agent package (configuration, driver, monitor, coverage, agent).
- The driven pins of an interface are nets, so one interface serves an active and a passive agent.
- An environment loads each configuration with `load(this, "<interface name>", UVM_ACTIVE or UVM_PASSIVE)`.
- AXI queued mode: the top sets `multi` of the interface, and items with `queued` set return at once and end with `done`. `b_hold` and `r_hold` keep BREADY and RREADY low. The monitor then publishes an item at the address, at the write response and at the end of each access (`ev`).
- `base_vseq_pkg.sv`: base virtual sequencer and base virtual sequence (`send_on`, `idle`, `reset`).
- `apb_reg_adapter_pkg.sv`: register adapter for `apb_item` and the base register with a bus backdoor.
- `AXI_Assertions.sv`, `APB_Assertions.sv`: protocol rules on one port. `axi_interface.sv`: AXI port of the monitors.
- `axi_random_stall.sv`: random ready and valid stalls. `axi_sparse_ram.sv`: sparse AXI4 subordinate memory with a run-time error window.
- Specifications: `Documentation/Spec/Amba AXI Spec.pdf`, `Documentation/Spec/Amba APB Spec.pdf`.
- Source order: `files.f` (read with `-F`).
