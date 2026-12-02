// =============================================================================
// ptw_driver_pkg.sv
// -----------------------------------------------------------------------------
// PTW driver: applies each ptw_item to the DUT through ptw_interface.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package ptw_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ptw_item_pkg::*;

    // =========================================================================
    // ptw_driver: drive PTW stimulus through the virtual interface
    // =========================================================================
    class ptw_driver extends base_driver #(ptw_item, virtual ptw_interface);

        `uvm_component_utils(ptw_driver)

        function new (string name = "ptw_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ptw_driver

endpackage:ptw_driver_pkg
