// Used by ddr5_env_pkg and ddr5_vseq_pkg.
package ddr5_vsequencer_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import base_vseq_pkg::*;
    import axi_item_pkg::*;
    import apb_item_pkg::*;

    // Used by ddr5_env as the virtual sequencer of the clock, AXI and APB agents.
    class ddr5_vsequencer extends base_vsequencer;

        `uvm_component_utils(ddr5_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "ddr5_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(axi_item)          axi_sqr;
        uvm_sequencer #(apb_item)          apb_sqr;
        virtual axi_agent_interface        axi_vif;
        virtual ddr5_phy_interface         phy_vif;

    endclass:ddr5_vsequencer

endpackage:ddr5_vsequencer_pkg
