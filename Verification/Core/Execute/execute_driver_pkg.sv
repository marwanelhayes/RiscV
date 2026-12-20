// Used by execute_agent_pkg.
package execute_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_agent_pkg.
    class execute_driver extends base_driver #(execute_item, virtual execute_interface);

        `uvm_component_utils(execute_driver)

        // Constructs the execute_driver component with its name and parent.
        function new (string name = "execute_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:execute_driver

endpackage:execute_driver_pkg
