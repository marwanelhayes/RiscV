// Used by soc_env_pkg.
package soc_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import soc_item_pkg::*;

    // Used by soc_env inside the tap of the chip.
    class soc_monitor extends base_monitor #(soc_item, virtual soc_interface);

        `uvm_component_utils(soc_monitor)

        // Constructs the monitor component.
        function new (string name = "soc_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:soc_monitor

endpackage:soc_monitor_pkg
