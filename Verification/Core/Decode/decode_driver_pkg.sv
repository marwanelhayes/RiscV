// Used by decode_agent_pkg.
package decode_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_agent_pkg.
    class decode_driver extends base_driver #(decode_item, virtual decode_interface);

        `uvm_component_utils(decode_driver)

        // Constructs the decode_driver component with its name and parent.
        function new (string name = "decode_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:decode_driver

endpackage:decode_driver_pkg
