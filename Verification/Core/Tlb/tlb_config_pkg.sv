// =============================================================================
// tlb_config_pkg.sv
// -----------------------------------------------------------------------------
// TLB environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package tlb_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // tlb_config: agent mode and tlb_interface handle
    // =========================================================================
    class tlb_config extends base_config #(virtual tlb_interface);

        `uvm_object_utils(tlb_config)

        function new (string name = "tlb_config");
            super.new(name);
        endfunction:new

    endclass:tlb_config

endpackage:tlb_config_pkg
