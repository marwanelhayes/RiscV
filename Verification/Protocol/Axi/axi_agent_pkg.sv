// Used by the block environments and virtual sequencers.
package axi_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import shared_pkg::*;
    import axi_item_pkg::*;

    // Used by axi_agent and its environments.
    class axi_config extends base_config #(virtual axi_agent_interface);

        `uvm_object_utils(axi_config)

        // Constructs the configuration object.
        function new (string name = "axi_config");
            super.new(name);
        endfunction:new

    endclass:axi_config

    // Used by axi_agent as the driver.
    class axi_driver extends base_driver #(axi_item, virtual axi_agent_interface);

        `uvm_component_utils(axi_driver)

        // Constructs the driver component.
        function new (string name = "axi_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:axi_driver

    // Used by axi_agent as the monitor.
    class axi_monitor extends base_monitor #(axi_item, virtual axi_agent_interface);

        `uvm_component_utils(axi_monitor)

        // Constructs the monitor component.
        function new (string name = "axi_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:axi_monitor

    // Used by axi_agent as the access coverage.
    class axi_subscriber extends uvm_subscriber #(axi_item);

        `uvm_component_utils(axi_subscriber)

        axi_item   sub_item;
        axi_resp_t worst;

        covergroup cvr_grp ();
            Dir_cg:   coverpoint sub_item.write { bins read = {0}; bins write = {1}; }
            Burst_cg: coverpoint sub_item.burst { bins fixed = {FIXED}; bins incr = {INCR}; }
            Len_cg:   coverpoint sub_item.len { bins single = {0}; bins short_burst = {[1:15]}; bins long_burst = {[16:255]}; }
            Resp_cg:  coverpoint worst { bins okay = {AXI_OKAY}; bins slverr = {AXI_SLVERR}; bins decerr = {AXI_DECERR}; }
            Overlap_cg: coverpoint sub_item.overlapped { bins alone = {0}; bins with_other = {1}; }
            Dir_x_Burst_cx:   cross Dir_cg, Burst_cg;
            Dir_x_Len_cx:     cross Dir_cg, Len_cg;
            Dir_x_Resp_cx:    cross Dir_cg, Resp_cg;
            Dir_x_Overlap_cx: cross Dir_cg, Overlap_cg;
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "axi_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one access.
        virtual function void write (axi_item t);
            if (t.ev != AXI_DONE)
                return;
            sub_item = t;
            worst = AXI_OKAY;
            foreach (t.resp[i])
            begin
                if (t.resp[i] > worst)
                    worst = t.resp[i];
            end
            cvr_grp.sample();
        endfunction:write

    endclass:axi_subscriber

    // Used by every environment with an AXI port: active as the manager, passive on an internal link.
    class axi_agent extends base_agent #(axi_item, axi_driver, axi_monitor, axi_config);

        `uvm_component_utils(axi_agent)

        // Constructs the agent component.
        function new (string name = "axi_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        axi_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = axi_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:axi_agent

endpackage:axi_agent_pkg
