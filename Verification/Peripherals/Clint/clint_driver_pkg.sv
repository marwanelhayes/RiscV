// =============================================================================
// clint_driver_pkg.sv
// -----------------------------------------------------------------------------
// CLINT driver: APB master. Each clint_item becomes one APB transfer (setup
// phase, access phase, Gap idle cycles) through clint_interface::drv2intf.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package clint_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clint_item_pkg::*;

    // =========================================================================
    // clint_driver: drive CLINT APB transfers through the virtual interface
    // =========================================================================
    class clint_driver extends base_driver #(clint_item, virtual clint_interface);

        `uvm_component_utils(clint_driver)

        function new (string name = "clint_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clint_driver

endpackage:clint_driver_pkg
