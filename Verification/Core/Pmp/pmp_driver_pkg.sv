// Used by pmp_agent_pkg.
package pmp_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // Used by pmp_agent_pkg.
    class pmp_driver extends base_driver #(pmp_item, virtual pmp_interface);

        `uvm_component_utils(pmp_driver)

        // Constructs the pmp_driver object and passes its name and parent to the base class.
        function new (string name = "pmp_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_driver

endpackage:pmp_driver_pkg
