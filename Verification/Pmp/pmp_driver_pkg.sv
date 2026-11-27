// =============================================================================
// pmp_driver_pkg.sv
// -----------------------------------------------------------------------------
// PMP driver: applies each pmp_item to the DUT through pmp_interface.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package pmp_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // =========================================================================
    // pmp_driver: drive PMP stimulus through the virtual interface
    // =========================================================================
    class pmp_driver extends base_driver #(pmp_item, virtual pmp_interface);

        `uvm_component_utils(pmp_driver)

        function new (string name = "pmp_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:pmp_driver

endpackage:pmp_driver_pkg
