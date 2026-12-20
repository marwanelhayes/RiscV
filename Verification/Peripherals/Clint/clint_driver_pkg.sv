// Used by clint_agent_pkg.
package clint_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_agent as the driver.
    class clint_driver extends base_driver #(clint_item, virtual clint_interface);

        `uvm_component_utils(clint_driver)

        // Constructs the driver component.
        function new (string name = "clint_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_driver

endpackage:clint_driver_pkg
