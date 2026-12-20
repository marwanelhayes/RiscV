// Used by execute_env_pkg.
package execute_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import execute_driver_pkg::*;
    import execute_monitor_pkg::*;
    import execute_config_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_env_pkg.
    class execute_agent extends base_agent #(execute_item, execute_driver, execute_monitor, execute_config);

        `uvm_component_utils(execute_agent)

        // Constructs the execute_agent component with its name and parent.
        function new (string name = "execute_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:execute_agent

endpackage:execute_agent_pkg
