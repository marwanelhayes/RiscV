// =============================================================================
// plic_driver_pkg.sv
// -----------------------------------------------------------------------------
// PLIC driver: APB master. Each plic_item becomes one APB transfer (setup then
// access phase), a source-line change or a reset cycle in plic_interface.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package plic_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    // =========================================================================
    // plic_driver: drive PLIC stimulus through the virtual interface
    // =========================================================================
    class plic_driver extends base_driver #(plic_item, virtual plic_interface);

        `uvm_component_utils(plic_driver)

        function new (string name = "plic_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:plic_driver

endpackage:plic_driver_pkg
