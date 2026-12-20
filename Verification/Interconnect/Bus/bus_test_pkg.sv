// Used by bus_top.
package bus_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import bus_env_pkg::*;
    import bus_seq_pkg::*;
    import bus_config_pkg::*;

    // Used by bus_top as the default UVM test.
    class bus_test extends block_test #(bus_config, bus_env, bus_seq, virtual bus_interface);

        `uvm_component_utils(bus_test)

        // Constructs the bus_test.
        function new (string name = "bus_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:bus_test

endpackage:bus_test_pkg
