// =============================================================================
// pmp_config_pkg.sv
// -----------------------------------------------------------------------------
// PMP environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package pmp_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // pmp_config: agent mode and pmp_interface handle
    // =========================================================================
    class pmp_config extends base_config #(virtual pmp_interface);

        `uvm_object_utils(pmp_config)

        function new (string name = "pmp_config");
            super.new(name);
        endfunction:new

    endclass:pmp_config

endpackage:pmp_config_pkg
