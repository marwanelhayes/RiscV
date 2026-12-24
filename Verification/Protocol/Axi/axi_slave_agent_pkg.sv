// Used by the block environments and virtual sequencers.
package axi_slave_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import axi_slave_item_pkg::*;

    // Used by axi_slave_agent and its environments.
    class axi_slave_config extends base_config #(virtual axi_slave_interface);

        `uvm_object_utils(axi_slave_config)

        // Constructs the configuration object.
        function new (string name = "axi_slave_config");
            super.new(name);
        endfunction:new

    endclass:axi_slave_config

    // Used by axi_slave_agent as the driver.
    class axi_slave_driver extends base_driver #(axi_slave_item, virtual axi_slave_interface);

        `uvm_component_utils(axi_slave_driver)

        // Constructs the driver component.
        function new (string name = "axi_slave_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:axi_slave_driver

    // Used by axi_slave_agent as the monitor.
    class axi_slave_monitor extends base_monitor #(axi_slave_item, virtual axi_slave_interface);

        `uvm_component_utils(axi_slave_monitor)

        // Constructs the monitor component.
        function new (string name = "axi_slave_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:axi_slave_monitor

    // Used by axi_slave_agent as the memory behaviour coverage.
    class axi_slave_subscriber extends uvm_subscriber #(axi_slave_item);

        `uvm_component_utils(axi_slave_subscriber)

        axi_slave_item sub_item;

        covergroup cvr_grp ();
            Stall_cg: coverpoint sub_item.StallPct { bins none = {0}; bins some = {[1:50]}; bins heavy = {[51:95]}; }
            Error_cg: coverpoint sub_item.ErrResp iff (sub_item.ErrOn) { bins slverr = {AXI_SLVERR}; bins decerr = {AXI_DECERR}; }
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "axi_slave_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one behaviour.
        virtual function void write (axi_slave_item t);
            sub_item = t;
            cvr_grp.sample();
        endfunction:write

    endclass:axi_slave_subscriber

    // Used by the environments with an AXI memory model.
    class axi_slave_agent extends base_agent #(axi_slave_item, axi_slave_driver, axi_slave_monitor, axi_slave_config);

        `uvm_component_utils(axi_slave_agent)

        // Constructs the agent component.
        function new (string name = "axi_slave_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        axi_slave_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = axi_slave_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:axi_slave_agent

endpackage:axi_slave_agent_pkg
