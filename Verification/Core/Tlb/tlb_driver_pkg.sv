// Used by tlb_agent_pkg.
package tlb_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // Used by tlb_agent_pkg.
    class tlb_driver extends base_driver #(tlb_item, virtual tlb_interface);

        `uvm_component_utils(tlb_driver)

        // Constructs the tlb_driver object and passes its name and parent to the base class.
        function new (string name = "tlb_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_driver

endpackage:tlb_driver_pkg
