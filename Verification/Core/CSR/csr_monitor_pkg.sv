// Used by csr_agent_pkg.
package csr_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_agent as the monitor type.
    class csr_monitor extends base_monitor #(csr_item, virtual csr_interface);

        `uvm_component_utils(csr_monitor)

        // Constructs the CSR monitor with the given name and parent.
        function new (string name = "csr_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:csr_monitor

endpackage:csr_monitor_pkg
