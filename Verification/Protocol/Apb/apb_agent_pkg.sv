// Used by periph_env_pkg and the block virtual sequencers.
package apb_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import apb_item_pkg::*;

    // Used by apb_agent and its environments.
    class apb_config extends base_config #(virtual apb_interface);

        `uvm_object_utils(apb_config)

        // Constructs the configuration object.
        function new (string name = "apb_config");
            super.new(name);
        endfunction:new

    endclass:apb_config

    // Used by apb_agent as the driver.
    class apb_driver extends base_driver #(apb_item, virtual apb_interface);

        `uvm_component_utils(apb_driver)

        // Constructs the driver component.
        function new (string name = "apb_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:apb_driver

    // Used by apb_agent as the monitor.
    class apb_monitor extends base_monitor #(apb_item, virtual apb_interface);

        `uvm_component_utils(apb_monitor)

        // Constructs the monitor component.
        function new (string name = "apb_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:apb_monitor

    // Used by apb_agent as the transfer coverage.
    class apb_subscriber extends uvm_subscriber #(apb_item);

        `uvm_component_utils(apb_subscriber)

        apb_item sub_item;

        covergroup cvr_grp ();
            Dir_cg:    coverpoint sub_item.PWrite { bins read = {0}; bins write = {1}; }
            Strobe_cg: coverpoint sub_item.PStrb iff(sub_item.PWrite) { bins none = {4'h0}; bins partial = {[4'h1:4'hE]}; bins full = {4'hF}; }
            Wait_cg:   coverpoint sub_item.Waits { bins none = {0}; bins some = {[1:$]}; }
            Idle_cg:   coverpoint sub_item.Idle { bins back_to_back = {0}; bins gap = {[1:$]}; }
            Error_cg:  coverpoint sub_item.PSlvErr { bins okay = {0}; bins error = {1}; }
            Dir_x_Wait_cx:  cross Dir_cg, Wait_cg;
            Dir_x_Idle_cx:  cross Dir_cg, Idle_cg;
            Dir_x_Error_cx: cross Dir_cg, Error_cg;
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "apb_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one transfer.
        virtual function void write (apb_item t);
            sub_item = t;
            cvr_grp.sample();
        endfunction:write

    endclass:apb_subscriber

    // Used by every environment with an APB port: active as the requester, passive on an internal bus.
    class apb_agent extends base_agent #(apb_item, apb_driver, apb_monitor, apb_config);

        `uvm_component_utils(apb_agent)

        // Constructs the agent component.
        function new (string name = "apb_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        apb_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = apb_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:apb_agent

endpackage:apb_agent_pkg
