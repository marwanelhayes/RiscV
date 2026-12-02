// =============================================================================
// bus_driver_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus driver: applies each bus_item to the DUT through bus_interface.
//
// All behaviour is inherited from tb_base_pkg::base_driver.
// =============================================================================
package bus_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_item_pkg::*;

    // =========================================================================
    // bus_driver: drive SoC bus stimulus through the virtual interface
    // =========================================================================
    class bus_driver extends base_driver #(bus_item, virtual bus_interface);

        `uvm_component_utils(bus_driver)

        function new (string name = "bus_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:bus_driver

endpackage:bus_driver_pkg
