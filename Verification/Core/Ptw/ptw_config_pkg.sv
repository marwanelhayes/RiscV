// =============================================================================
// ptw_config_pkg.sv
// -----------------------------------------------------------------------------
// PTW environment configuration: agent mode and virtual interface.
//
// All behaviour is inherited from tb_base_pkg::base_config.
// =============================================================================
package ptw_config_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;

    // =========================================================================
    // ptw_config: agent mode and ptw_interface handle
    // =========================================================================
    class ptw_config extends base_config #(virtual ptw_interface);

        `uvm_object_utils(ptw_config)

        function new (string name = "ptw_config");
            super.new(name);
        endfunction:new

    endclass:ptw_config

endpackage:ptw_config_pkg
