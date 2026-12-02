// =============================================================================
// clint_config_pkg.sv
// -----------------------------------------------------------------------------
// CLINT environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package clint_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // clint_config: agent mode and clint_interface handle
    // =========================================================================
    class clint_config extends base_config #(virtual clint_interface);

        `uvm_object_utils(clint_config)

        function new (string name = "clint_config");
            super.new(name);
        endfunction:new

    endclass:clint_config

endpackage:clint_config_pkg
