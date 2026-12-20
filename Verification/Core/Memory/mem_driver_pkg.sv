// Used by mem_agent_pkg.
package mem_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_agent as the driver type.
    class mem_driver extends base_driver #(mem_item, virtual mem_interface);

        `uvm_component_utils(mem_driver)

        // Constructs the memory driver with the given name and parent.
        function new (string name = "mem_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:mem_driver

endpackage:mem_driver_pkg
