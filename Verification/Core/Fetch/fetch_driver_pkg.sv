// Used by fetch_agent_pkg.
package fetch_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import fetch_item_pkg::*;

    // Used by fetch_agent_pkg.
    class fetch_driver extends base_driver #(fetch_item, virtual fetch_interface);

        `uvm_component_utils(fetch_driver)

        // Constructs the fetch_driver component with its name and parent.
        function new (string name = "fetch_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:fetch_driver

endpackage:fetch_driver_pkg
