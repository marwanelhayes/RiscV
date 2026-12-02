// =============================================================================
// bus_test_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus test: active bus_env driven by bus_seq.
//
// Configuration, environment, main sequence and objection handling come from
// tb_base_pkg::block_test.
// =============================================================================
package bus_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_env_pkg::*;
    import bus_seq_pkg::*;
    import bus_config_pkg::*;

    // =========================================================================
    // bus_test: stand-alone SoC bus test
    // =========================================================================
    class bus_test extends block_test #(bus_config, bus_env, bus_seq, virtual bus_interface);

        `uvm_component_utils(bus_test)

        function new (string name = "bus_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:bus_test

endpackage:bus_test_pkg
