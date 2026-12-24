// Used by base_vseq_pkg, periph_env_pkg and the block environments.
package clock_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import clock_item_pkg::*;

    // Used by clock_agent and its environments.
    class clock_config extends base_config #(virtual clock_interface);

        `uvm_object_utils(clock_config)

        // Constructs the configuration object.
        function new (string name = "clock_config");
            super.new(name);
        endfunction:new

    endclass:clock_config

    // Used by clock_agent as the driver.
    class clock_driver extends base_driver #(clock_item, virtual clock_interface);

        `uvm_component_utils(clock_driver)

        // Constructs the driver component.
        function new (string name = "clock_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clock_driver

    // Used by clock_agent as the monitor.
    class clock_monitor extends base_monitor #(clock_item, virtual clock_interface);

        `uvm_component_utils(clock_monitor)

        // Constructs the monitor component.
        function new (string name = "clock_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:clock_monitor

    // Used by clock_agent as the reset coverage.
    class clock_subscriber extends uvm_subscriber #(clock_item);

        `uvm_component_utils(clock_subscriber)

        clock_item sub_item;

        covergroup cvr_grp ();
            ResetLength_cg: coverpoint sub_item.Cycles iff(!sub_item.rst) { bins one = {1}; bins more = {[2:$]}; }
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "clock_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one reset level.
        virtual function void write (clock_item t);
            sub_item = t;
            cvr_grp.sample();
        endfunction:write

    endclass:clock_subscriber

    // Used by every environment that owns a clock domain, to drive reset, idle time and the slow tick.
    class clock_agent extends base_agent #(clock_item, clock_driver, clock_monitor, clock_config);

        `uvm_component_utils(clock_agent)

        // Constructs the agent component.
        function new (string name = "clock_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        clock_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = clock_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:clock_agent

endpackage:clock_agent_pkg
