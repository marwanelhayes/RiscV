// Used by execute_agent_pkg.
package execute_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_agent_pkg.
    class execute_monitor extends base_monitor #(execute_item, virtual execute_interface);

        `uvm_component_utils(execute_monitor)

        // Constructs the execute_monitor component with its name and parent.
        function new (string name = "execute_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:execute_monitor

endpackage:execute_monitor_pkg
