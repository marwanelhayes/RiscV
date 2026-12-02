// =============================================================================
// plic_config_pkg.sv
// -----------------------------------------------------------------------------
// PLIC environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package plic_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // plic_config: agent mode and plic_interface handle
    // =========================================================================
    class plic_config extends base_config #(virtual plic_interface);

        `uvm_object_utils(plic_config)

        function new (string name = "plic_config");
            super.new(name);
        endfunction:new

    endclass:plic_config

endpackage:plic_config_pkg
