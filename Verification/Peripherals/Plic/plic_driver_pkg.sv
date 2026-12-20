// Used by plic_agent_pkg.
package plic_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // Used by plic_agent_pkg as the driver parameter of plic_agent.
    class plic_driver extends base_driver #(plic_item, virtual plic_interface);

        `uvm_component_utils(plic_driver)

        // Creates the driver with its UVM name and parent.
        function new (string name = "plic_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_driver

endpackage:plic_driver_pkg
