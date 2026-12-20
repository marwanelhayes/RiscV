// Used by bus_agent_pkg.
package bus_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // Used by bus_agent.
    class bus_driver extends base_driver #(bus_item, virtual bus_interface);

        `uvm_component_utils(bus_driver)

        // Constructs the bus_driver.
        function new (string name = "bus_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_driver

endpackage:bus_driver_pkg
