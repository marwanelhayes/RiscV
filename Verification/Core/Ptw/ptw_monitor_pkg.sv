// Used by ptw_agent_pkg.
package ptw_monitor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_agent_pkg.
    class ptw_monitor extends base_monitor #(ptw_item, virtual ptw_interface);

        `uvm_component_utils(ptw_monitor)

        // Constructs the ptw_monitor object and passes its name and parent to the base class.
        function new (string name = "ptw_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_monitor

endpackage:ptw_monitor_pkg
