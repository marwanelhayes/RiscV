// =============================================================================
// bus_config_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package bus_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // bus_config: agent mode and bus_interface handle
    // =========================================================================
    class bus_config extends base_config #(virtual bus_interface);

        `uvm_object_utils(bus_config)

        function new (string name = "bus_config");
            super.new(name);
        endfunction:new

    endclass:bus_config

endpackage:bus_config_pkg
