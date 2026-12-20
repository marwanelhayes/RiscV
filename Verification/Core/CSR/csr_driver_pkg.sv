// Used by csr_agent_pkg.
package csr_driver_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_agent as the driver type.
    class csr_driver extends base_driver #(csr_item, virtual csr_interface);

        `uvm_component_utils(csr_driver)

        // Constructs the CSR driver with the given name and parent.
        function new (string name = "csr_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:csr_driver

endpackage:csr_driver_pkg
