// Used by the block environments and virtual sequencers.
package irq_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import irq_item_pkg::*;

    // Used by irq_agent and its environments.
    class irq_config extends base_config #(virtual irq_interface);

        `uvm_object_utils(irq_config)

        // Constructs the configuration object.
        function new (string name = "irq_config");
            super.new(name);
        endfunction:new

    endclass:irq_config

    // Used by irq_agent as the driver.
    class irq_driver extends base_driver #(irq_item, virtual irq_interface);

        `uvm_component_utils(irq_driver)

        // Constructs the driver component.
        function new (string name = "irq_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:irq_driver

    // Used by irq_agent as the monitor.
    class irq_monitor extends base_monitor #(irq_item, virtual irq_interface);

        `uvm_component_utils(irq_monitor)

        // Constructs the monitor component.
        function new (string name = "irq_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:irq_monitor

    // Used by irq_agent as the interrupt line coverage.
    class irq_subscriber extends uvm_subscriber #(irq_item);

        `uvm_component_utils(irq_subscriber)

        irq_item sub_item;

        covergroup cvr_grp ();
            Active_cg: coverpoint $countones(sub_item.Lines) { bins none = {0}; bins one = {1}; bins several = {[2:32]}; }
            Hold_cg:   coverpoint sub_item.Hold { bins one = {1}; bins few = {[2:8]}; bins many = {[9:$]}; }
            Active_x_Hold_cx: cross Active_cg, Hold_cg;
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "irq_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one set of levels.
        virtual function void write (irq_item t);
            sub_item = t;
            cvr_grp.sample();
        endfunction:write

    endclass:irq_subscriber

    // Used by every environment with interrupt inputs.
    class irq_agent extends base_agent #(irq_item, irq_driver, irq_monitor, irq_config);

        `uvm_component_utils(irq_agent)

        // Constructs the agent component.
        function new (string name = "irq_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        irq_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = irq_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:irq_agent

endpackage:irq_agent_pkg
