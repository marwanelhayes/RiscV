// Used by flp_agent_pkg.
package flp_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import flp_item_pkg::*;

    // Used by flp_agent_pkg.
    class flp_driver extends base_driver #(flp_item, virtual flp_interface);

        `uvm_component_utils(flp_driver)

        // Constructs the flp_driver component with its name and parent.
        function new (string name = "flp_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:flp_driver

endpackage:flp_driver_pkg
