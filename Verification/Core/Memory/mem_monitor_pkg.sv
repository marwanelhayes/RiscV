// Used by mem_agent_pkg.
package mem_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_agent as the monitor type.
    class mem_monitor extends base_monitor #(mem_item, virtual mem_interface);

        `uvm_component_utils(mem_monitor)

        // Constructs the memory monitor with the given name and parent.
        function new (string name = "mem_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:mem_monitor

endpackage:mem_monitor_pkg
