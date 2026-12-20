// Used by ptw_agent_pkg.
package ptw_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_agent_pkg.
    class ptw_driver extends base_driver #(ptw_item, virtual ptw_interface);

        `uvm_component_utils(ptw_driver)

        // Constructs the ptw_driver object and passes its name and parent to the base class.
        function new (string name = "ptw_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_driver

endpackage:ptw_driver_pkg
