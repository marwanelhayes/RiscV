// Used by writeback_top.
package writeback_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_env_pkg::*;
    import writeback_seq_pkg::*;
    import writeback_config_pkg::*;

    // Used by writeback_top.
    class writeback_test extends block_test #(writeback_config, writeback_env, writeback_seq, virtual writeback_interface);

        `uvm_component_utils(writeback_test)

        // Constructs the writeback_test object and passes its name and parent to the base class.
        function new (string name = "writeback_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

    endclass:writeback_test

endpackage:writeback_test_pkg
