// Used by hazard_agent_pkg.
package hazard_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import hazard_item_pkg::*;

    // Used by hazard_agent_pkg.
    class hazard_driver extends base_driver #(hazard_item, virtual hazard_interface);

        `uvm_component_utils(hazard_driver)

        // Constructs the hazard_driver object and passes its name and parent to the base class.
        function new (string name = "hazard_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:hazard_driver

endpackage:hazard_driver_pkg
