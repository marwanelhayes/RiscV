// Used by writeback_env_pkg.
package writeback_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_driver_pkg::*;
    import writeback_monitor_pkg::*;
    import writeback_config_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_env_pkg.
    class writeback_agent extends base_agent #(writeback_item, writeback_driver, writeback_monitor, writeback_config);

        `uvm_component_utils(writeback_agent)

        // Constructs the writeback_agent object and passes its name and parent to the base class.
        function new (string name = "writeback_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:writeback_agent

endpackage:writeback_agent_pkg
