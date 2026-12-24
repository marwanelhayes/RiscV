// Used by bus_seq_pkg, hazard_test_pkg and other block packages via import.
package tb_base_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    string program_dir;

    // Stores the program directory that program_file prefixes; returns 1.
    function automatic bit set_program_dir (string dir);
        program_dir = dir;
        return 1;
    endfunction:set_program_dir

    // Returns the path of a program file inside the program directory; fatal if the directory is unset.
    function automatic string program_file (string name);
        if(program_dir == "")
            `uvm_fatal("PROGRAM_DIR", "Program directory not set: elaborate the top with -gPROGRAM_DIR=<dir>")
        return {program_dir, "/", name};
    endfunction:program_file

    // Used by bus_config_pkg, hazard_config_pkg and other *_config_pkg packages as the base class.
    class base_config #(type VIF) extends uvm_object;

        `uvm_object_param_utils(base_config #(VIF))

        // Constructs the configuration object.
        function new (string name = "base_config");
            super.new(name);
        endfunction:new

        uvm_active_passive_enum enable;
        VIF vif;

        // Sets the mode and takes the interface that the top registered under the given name.
        function void load (uvm_component cntxt, string intf, uvm_active_passive_enum mode);
            enable = mode;
            if(!uvm_config_db #(VIF)::get(cntxt, "", intf, vif))
                `uvm_fatal(get_type_name(), {"Couldn't receive interface ", intf})
        endfunction:load

    endclass:base_config

    // Used by bus_driver_pkg, hazard_driver_pkg and other *_driver_pkg packages as the base class.
    class base_driver #(type ITEM, type VIF) extends uvm_driver #(ITEM);

        `uvm_component_param_utils(base_driver #(ITEM, VIF))

        // Constructs the driver under the given parent.
        function new (string name = "base_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        VIF vif;
        ITEM drv_item;

        // Initialises the interface, then drives every sequence item onto it.
        virtual task run_phase (uvm_phase phase);
            super.run_phase(phase);
            vif.initialize();
            forever
            begin:drive
                seq_item_port.get_next_item(drv_item);
                vif.drv2intf(drv_item);
                `uvm_info(get_type_name(), drv_item.convert2str(), UVM_DEBUG)
                seq_item_port.item_done();
            end:drive
        endtask:run_phase

    endclass:base_driver

    // Used by bus_monitor_pkg, hazard_monitor_pkg and other *_monitor_pkg packages as the base class.
    class base_monitor #(type ITEM, type VIF) extends uvm_monitor;

        `uvm_component_param_utils(base_monitor #(ITEM, VIF))

        // Constructs the monitor under the given parent.
        function new (string name = "base_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_analysis_port #(ITEM) mon_port;
        ITEM mon_item, cloned_item;
        VIF vif;

        // Creates the analysis port and the monitor item.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            mon_port = new("mon_port", this);
            mon_item = ITEM::type_id::create("mon_item");
        endfunction:build_phase

        // Samples the interface forever and publishes a clone of each item so subscribers never share the sampling object.
        virtual task run_phase (uvm_phase phase);
            super.run_phase(phase);
            forever
            begin:monitoring
                vif.intf2mon(mon_item);
                if(!$cast(cloned_item, mon_item.clone()))
                    `uvm_fatal(get_type_name(), "Failed to clone the monitor item")
                mon_port.write(cloned_item);
                `uvm_info(get_type_name(), cloned_item.convert2str(), UVM_HIGH)
            end:monitoring
        endtask:run_phase

    endclass:base_monitor

    // Used by bus_agent_pkg, hazard_agent_pkg and other *_agent_pkg packages as the base class.
    class base_agent #(type ITEM, type DRV, type MON, type CFG) extends uvm_agent;

        `uvm_component_param_utils(base_agent #(ITEM, DRV, MON, CFG))

        // Constructs the agent under the given parent.
        function new (string name = "base_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        DRV drv;
        MON mon;
        uvm_sequencer #(ITEM) seq;
        CFG configuration;

        // Creates the driver and sequencer when active, and always creates the monitor.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(CFG)::get(this, "", "CONFG", configuration))
                `uvm_fatal(get_type_name(), "Agent couldn't receive configuration object")
            if(configuration.enable == UVM_ACTIVE)
            begin
                drv = DRV::type_id::create("drv", this);
                seq = uvm_sequencer #(ITEM)::type_id::create("seq", this);
            end
            mon = MON::type_id::create("mon", this);
        endfunction:build_phase

        // Connects the driver to the sequencer when active and gives the monitor its interface.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            if(configuration.enable == UVM_ACTIVE)
            begin
                drv.vif = configuration.vif;
                drv.seq_item_port.connect(seq.seq_item_export);
            end
            mon.vif = configuration.vif;
        endfunction:connect_phase

    endclass:base_agent

    // Used by environments whose stimulus comes from shared agents: the monitor of the block interface, with no driver.
    class base_tap #(type MON, type CFG) extends uvm_agent;

        `uvm_component_param_utils(base_tap #(MON, CFG))

        // Constructs the tap under the given parent.
        function new (string name = "base_tap", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        MON mon;
        CFG configuration;
        uvm_sequencer_base seq;

        // Creates the monitor.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(CFG)::get(this, "", "CONFG", configuration))
                `uvm_fatal(get_type_name(), "Tap couldn't receive configuration object")
            mon = MON::type_id::create("mon", this);
        endfunction:build_phase

        // Gives the monitor its interface.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            mon.vif = configuration.vif;
        endfunction:connect_phase

    endclass:base_tap

    // Used by bus_predictor_pkg, hazard_predictor_pkg and other *_predictor_pkg packages as the base class.
    virtual class base_predictor #(type ITEM) extends uvm_subscriber #(ITEM);

        // Constructs the predictor under the given parent.
        function new (string name = "base_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_analysis_port #(ITEM) exp_port;

        // Creates the expected-result analysis port.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp_port = new("exp_port", this);
        endfunction:build_phase

    endclass:base_predictor

    // Used by bus_scoreboard_pkg, hazard_scoreboard_pkg and other *_scoreboard_pkg packages as the base class.
    class base_scoreboard #(type ITEM) extends uvm_scoreboard;

        `uvm_component_param_utils(base_scoreboard #(ITEM))

        // Constructs the scoreboard under the given parent.
        function new (string name = "base_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_tlm_analysis_fifo #(ITEM) actual_fifo;
        uvm_tlm_analysis_fifo #(ITEM) expected_fifo;

        int success;
        int fail;
        bit unpaired;
        bit may_be_idle;

        // Creates the actual and expected analysis FIFOs.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            actual_fifo   = new("actual_fifo",   this);
            expected_fifo = new("expected_fifo", this);
        endfunction:build_phase

        // Compares actual and expected items in arrival order until the run ends.
        virtual task run_phase (uvm_phase phase);
            ITEM act, exp;
            super.run_phase(phase);
            forever
            begin
                actual_fifo.get(act);
                unpaired = 1;
                expected_fifo.get(exp);
                unpaired = 0;
                check_one(act, exp);
            end
        endtask:run_phase

        // Flushes both FIFOs at reset.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            actual_fifo.flush();
            expected_fifo.flush();
        endtask:reset_phase

        // Compares one actual item with its expected item; ITEM::do_compare decides which fields are checked.
        virtual function void check_one (ITEM act, ITEM exp);
            if(!act.compare(exp))
            begin
                `uvm_error(get_type_name(), {"Actual and expected items do not match",
                                             "\n  Expected: ", exp.convert2str(),
                                             "\n  Actual:   ", act.convert2str()})
                fail++;
            end
            else
            begin
                success++;
            end
        endfunction:check_one

        // Fails when items are left without a partner or when nothing was compared in a run that must have items.
        virtual function void check_phase (uvm_phase phase);
            super.check_phase(phase);
            if(unpaired || actual_fifo.used() != 0 || expected_fifo.used() != 0)
                `uvm_error(get_type_name(), $sformatf("Items left over: %0d actual, %0d expected",
                                                      actual_fifo.used() + unpaired, expected_fifo.used()))
            if(success + fail == 0 && !may_be_idle)
                `uvm_error(get_type_name(), "No item was compared")
        endfunction:check_phase

        // Prints the success and fail counts.
        virtual function void report_phase (uvm_phase phase);
            super.report_phase(phase);
            `uvm_info(get_type_name(), $sformatf("Success count = %0d", success), UVM_MEDIUM)
            `uvm_info(get_type_name(), $sformatf("Fail count = %0d", fail), UVM_MEDIUM)
        endfunction:report_phase

    endclass:base_scoreboard

    // Used by bus_env_pkg, hazard_env_pkg and other *_env_pkg packages as the base class.
    class base_env #(type CFG, type AGENT, type SB, type SUB, type PRED) extends uvm_env;

        `uvm_component_param_utils(base_env #(CFG, AGENT, SB, SUB, PRED))

        // Constructs the environment under the given parent.
        function new (string name = "base_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        AGENT agent;
        SB    scoreboard;
        SUB   sub;
        PRED  predictor;
        CFG   configuration;
        uvm_sequencer_base main_sqr;

        // Receives the configuration, shares it with the agent and creates the sub-components.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(CFG)::get(this, "", "CONFG", configuration))
                `uvm_fatal(get_type_name(), "Environment couldn't receive configuration object")
            uvm_config_db #(CFG)::set(this, "agent", "CONFG", configuration);
            agent      = AGENT::type_id::create("agent", this);
            scoreboard = SB   ::type_id::create("scoreboard", this);
            sub        = SUB  ::type_id::create("sub", this);
            predictor  = PRED ::type_id::create("predictor", this);
        endfunction:build_phase

        // Connects the monitor output to the coverage subscriber, the predictor and the actual FIFO.
        virtual function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            main_sqr = agent.seq;
            agent.mon.mon_port.connect(sub.analysis_export);
            agent.mon.mon_port.connect(predictor.analysis_export);
            agent.mon.mon_port.connect(scoreboard.actual_fifo.analysis_export);
            predictor.exp_port.connect(scoreboard.expected_fifo.analysis_export);
        endfunction:connect_phase

    endclass:base_env

    // Used by bus_seq_pkg, tlb_seq_pkg and other *_seq_pkg packages as the base class.
    class base_seq #(type ITEM) extends uvm_sequence #(ITEM);

        `uvm_object_param_utils(base_seq #(ITEM))

        // Constructs the sequence with the given name.
        function new (string name = "base_seq");
            super.new(name);
        endfunction:new

        int unsigned num_items;
        ITEM item;

        // Randomizes the item; override to add inline constraints or post-randomization edits.
        virtual function bit randomize_item ();
            return item.randomize();
        endfunction:randomize_item

        // Creates one item and sends num_items randomized items to the sequencer.
        virtual task body ();
            item = ITEM::type_id::create("item");
            repeat(num_items)
            begin:main_sequence
                start_item(item);
                if(!randomize_item())
                    `uvm_error(get_type_name(), "Item randomization failed")
                `uvm_info(get_type_name(), item.convert2str(), UVM_DEBUG)
                finish_item(item);
            end:main_sequence
        endtask:body

    endclass:base_seq

    // Used by risc_test_pkg and block_test as the base test class.
    class base_test extends uvm_test;

        `uvm_component_utils(base_test)

        // Constructs the test under the given name and parent.
        function new (string name = "base_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        time run_limit = 100ms;

        // Sets the simulated time limit of a hung test and prints the component topology.
        virtual function void end_of_elaboration_phase (uvm_phase phase);
            super.end_of_elaboration_phase(phase);
            uvm_top.set_timeout(run_limit);
            uvm_top.print_topology();
        endfunction:end_of_elaboration_phase

    endclass:base_test

    // Used by bus_test_pkg, hazard_test_pkg and other *_test_pkg packages as the base class.
    class block_test #(type CFG, type ENV, type SEQ, type VIF) extends base_test;

        `uvm_component_param_utils(block_test #(CFG, ENV, SEQ, VIF))

        // Constructs the block test under the given name and parent.
        function new (string name = "block_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        ENV env;
        SEQ main_sequence;
        CFG configuration;

        // Creates the configuration, obtains the interface, and creates the environment and main sequence.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            configuration = CFG::type_id::create("configuration", this);
            configuration.enable = UVM_ACTIVE;
            if(!uvm_config_db #(VIF)::get(this, "", "INTF", configuration.vif))
                `uvm_fatal(get_type_name(), "Couldn't receive interface")
            uvm_config_db #(CFG)::set(this, "env", "CONFG", configuration);
            env = ENV::type_id::create("env", this);
            main_sequence = SEQ::type_id::create("main_sequence", this);
        endfunction:build_phase

        // Hook run before the main sequence; override for initial checks or extra sequences.
        virtual task pre_main ();
        endtask:pre_main

        // Hook run after the main sequence; override for final sweeps.
        virtual task post_main ();
        endtask:post_main

        // Runs the hooks around the main sequence under an objection; the drain time lets the monitors sample the last item.
        virtual task run_phase (uvm_phase phase);
            uvm_objection objection = phase.get_objection();
            super.run_phase(phase);
            objection.set_drain_time(this, 200ns);
            phase.raise_objection(this);
            pre_main();
            main_sequence.start(env.main_sqr);
            post_main();
            phase.drop_objection(this);
        endtask:run_phase

    endclass:block_test

endpackage:tb_base_pkg
