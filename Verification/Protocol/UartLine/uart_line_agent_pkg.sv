// Used by the block environments and virtual sequencers.
package uart_line_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_line_item_pkg::*;

    // Used by uart_line_agent and its environments.
    class uart_line_config extends base_config #(virtual uart_line_interface);

        `uvm_object_utils(uart_line_config)

        // Constructs the configuration object.
        function new (string name = "uart_line_config");
            super.new(name);
        endfunction:new

    endclass:uart_line_config

    // Used by uart_line_agent as the driver.
    class uart_line_driver extends base_driver #(uart_line_item, virtual uart_line_interface);

        `uvm_component_utils(uart_line_driver)

        // Constructs the driver component.
        function new (string name = "uart_line_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_line_driver

    // Used by uart_line_agent as the monitor.
    class uart_line_monitor extends base_monitor #(uart_line_item, virtual uart_line_interface);

        `uvm_component_utils(uart_line_monitor)

        // Constructs the monitor component.
        function new (string name = "uart_line_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:uart_line_monitor

    // Used by uart_line_agent as the byte coverage.
    class uart_line_subscriber extends uvm_subscriber #(uart_line_item);

        `uvm_component_utils(uart_line_subscriber)

        uart_line_item sub_item;

        covergroup cvr_grp ();
            Line_cg: coverpoint {sub_item.RxValid === 1'b1, sub_item.TxValid === 1'b1} { bins tx = {2'b01}; bins rx = {2'b10}; bins both = {2'b11}; }
            Gap_cg:  coverpoint sub_item.Delay { bins back_to_back = {0}; bins gap = {[1:$]}; }
        endgroup:cvr_grp

        // Constructs the subscriber and its covergroup.
        function new (string name = "uart_line_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        // Samples the coverage of one cycle with a byte.
        virtual function void write (uart_line_item t);
            sub_item = t;
            cvr_grp.sample();
        endfunction:write

    endclass:uart_line_subscriber

    // Used by every environment with a UART byte line.
    class uart_line_agent extends base_agent #(uart_line_item, uart_line_driver, uart_line_monitor, uart_line_config);

        `uvm_component_utils(uart_line_agent)

        // Constructs the agent component.
        function new (string name = "uart_line_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uart_line_subscriber sub;

        // Creates the coverage subscriber.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sub = uart_line_subscriber::type_id::create("sub", this);
        endfunction:build_phase

        // Connects the monitor to the coverage subscriber.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.mon_port.connect(sub.analysis_export);
        endfunction:connect_phase

    endclass:uart_line_agent

endpackage:uart_line_agent_pkg
