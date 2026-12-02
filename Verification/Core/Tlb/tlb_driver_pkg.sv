// =============================================================================
// tlb_driver_pkg.sv
// -----------------------------------------------------------------------------
// TLB driver: applies each tlb_item to the DUT through tlb_interface.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package tlb_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import tlb_item_pkg::*;

    // =========================================================================
    // tlb_driver: drive TLB stimulus through the virtual interface
    // =========================================================================
    class tlb_driver extends base_driver #(tlb_item, virtual tlb_interface);

        `uvm_component_utils(tlb_driver)

        function new (string name = "tlb_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:tlb_driver

endpackage:tlb_driver_pkg
