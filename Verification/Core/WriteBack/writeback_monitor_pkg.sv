// Used by writeback_agent_pkg.
package writeback_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_agent_pkg.
    class writeback_monitor extends base_monitor #(writeback_item, virtual writeback_interface);

        `uvm_component_utils(writeback_monitor)

        // Constructs the writeback_monitor object and passes its name and parent to the base class.
        function new (string name = "writeback_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:writeback_monitor

endpackage:writeback_monitor_pkg
