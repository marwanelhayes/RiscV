// Used by decode_env_pkg.
package decode_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_driver_pkg::*;
    import decode_monitor_pkg::*;
    import decode_config_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_env_pkg.
    class decode_agent extends base_agent #(decode_item, decode_driver, decode_monitor, decode_config);

        `uvm_component_utils(decode_agent)

        // Constructs the decode_agent component with its name and parent.
        function new (string name = "decode_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:decode_agent

endpackage:decode_agent_pkg
