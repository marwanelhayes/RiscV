// Used by writeback_agent_pkg.
package writeback_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_agent_pkg.
    class writeback_driver extends base_driver #(writeback_item, virtual writeback_interface);

        `uvm_component_utils(writeback_driver)

        // Constructs the writeback_driver object and passes its name and parent to the base class.
        function new (string name = "writeback_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:writeback_driver

endpackage:writeback_driver_pkg
