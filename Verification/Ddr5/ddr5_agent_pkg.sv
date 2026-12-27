// Used by ddr5_env_pkg as the passive agent of the command and data port.
package ddr5_agent_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import ddr5_tb_pkg::*;
    import ddr5_item_pkg::*;

    // Used by ddr5_env as its configuration.
    class ddr5_config extends base_config #(virtual ddr5_phy_interface);

        `uvm_object_utils(ddr5_config)

        // Constructs the configuration object.
        function new (string name = "ddr5_config");
            super.new(name);
        endfunction:new

    endclass:ddr5_config

    // Used by ddr5_tap to decode the commands, write words, training signals and resets of the port.
    class ddr5_sampler extends uvm_monitor;

        `uvm_component_utils(ddr5_sampler)

        // Constructs the monitor.
        function new (string name = "ddr5_sampler", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        virtual ddr5_phy_interface        vif;
        uvm_analysis_port #(ddr5_item)    mon_port;

        ddr5_item    pend;
        bit [13:0]   first;
        int unsigned second_in;
        bit          mpc_run;
        bit          half;
        bit [127:0]  word0;
        bit [15:0]   mask0;
        longint      cyc0;
        bit          req_was;
        bit          done_was;
        int unsigned reset_edges;

        // Creates the analysis port.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            mon_port = new("mon_port", this);
        endfunction:build_phase

        // Watches the reset and samples every controller clock.
        virtual task run_phase (uvm_phase phase);
            super.run_phase(phase);
            fork
                forever
                begin
                    @(negedge vif.rst);
                    on_reset();
                end
                forever
                begin
                    @(vif.pck);
                    sample_edge();
                end
            join
        endtask:run_phase

        // Returns a new event item of the given kind, stamped with the present clock.
        function ddr5_item make (ddr5_kind_t kind);
            ddr5_item t;
            t = ddr5_item::type_id::create("t");
            t.kind = kind;
            t.cyc = ddr5_cycle();
            return t;
        endfunction:make

        // Publishes the reset and forgets every partly seen command and word.
        function void on_reset ();
            ddr5_item t;
            t = make(DI_RESET);
            second_in = 0;
            mpc_run = 0;
            half = 0;
            req_was = 0;
            done_was = 0;
            reset_edges = 0;
            ddr5_ref_count = 0;
            mon_port.write(t);
        endfunction:on_reset

        // Checks the reset levels, or decodes one controller clock of the port.
        function void sample_edge ();
            logic [3:0]       cs_n;
            logic [3:0][13:0] ca;
            ddr5_item         t;
            if (vif.rst !== 1'b1)
            begin
                reset_edges++;
                if (reset_edges > 2 && (vif.pck.DfiResetN !== 1'b0 || vif.pck.DfiCsN !== 4'h0))
                    `uvm_error(get_type_name(), "RESET_n or CS_n is not low in reset")
                return;
            end
            cs_n = vif.pck.DfiCsN;
            ca = vif.pck.DfiCa;
            for (int p = 0; p < 4; p++)
            begin
                decode_phase(p, cs_n[p], ca[p]);
            end
            if (vif.pck.DfiWrEn === 1'b1)
            begin
                if (!half)
                begin
                    word0 = vif.pck.DfiWrData;
                    mask0 = vif.pck.DfiWrMask;
                    cyc0 = ddr5_cycle();
                end
                else
                begin
                    t = make(DI_WORDS);
                    t.cyc = cyc0;
                    t.cyc2 = ddr5_cycle();
                    t.data = {vif.pck.DfiWrData, word0};
                    t.mask = {vif.pck.DfiWrMask, mask0};
                    mon_port.write(t);
                end
                half = !half;
            end
            if ((vif.pck.TrainReq === 1'b1) != req_was || (vif.pck.TrainDone === 1'b1) != done_was)
            begin
                t = make(DI_TRAIN);
                t.train_req = (vif.pck.TrainReq === 1'b1);
                t.train_done = (vif.pck.TrainDone === 1'b1);
                t.train_stage = (vif.pck.TrainStage === 1'b1);
                req_was = t.train_req;
                done_was = t.train_done;
                mon_port.write(t);
            end
        endfunction:sample_edge

        // Decodes one device clock: the second half of a two-cycle command comes two clocks after the first.
        function void decode_phase (int unsigned p, logic cs_n, logic [13:0] ca);
            if (second_in != 0)
            begin
                second_in--;
                if (second_in == 0)
                    second_half(ca);
                return;
            end
            if (cs_n !== 1'b0)
            begin
                mpc_run = 0;
                return;
            end
            if (mpc_run && ca[4:0] === 5'b01111)
                return;
            mpc_run = 0;
            pend = make(DI_CMD);
            pend.phase = p;
            if (ca[1] === 1'b0)
            begin
                first = ca;
                second_in = 2;
                return;
            end
            // Selects the one-cycle command from its low command bits.
            case (ca[4:0])
                5'b10011:
                begin
                    pend.cmd = DDR5_REF;
                    ddr5_ref_count++;
                end
                5'b01111:
                begin
                    pend.cmd = DDR5_MPC;
                    pend.op = ca[12:5];
                    mpc_run = 1;
                end
                5'b11111: return;
                default:  pend.cmd = DDR5_ILLEGAL;
            endcase
            mon_port.write(pend);
        endfunction:decode_phase

        // Completes a two-cycle command with its second half.
        function void second_half (logic [13:0] ca);
            pend.bg = first[9:8];
            pend.ba = first[7:6];
            if (first[1:0] == 2'b00)
            begin
                pend.cmd = DDR5_ACT;
                pend.row = {ca[11:0], first[5:2]};
            end
            else
            begin
                // Selects the two-cycle column or mode register command.
                case (first[4:0])
                    5'b11101: pend.cmd = DDR5_RD;
                    5'b01101: pend.cmd = DDR5_WR;
                    5'b00101: pend.cmd = DDR5_MRW;
                    default:  pend.cmd = DDR5_ILLEGAL;
                endcase
                pend.col = ca[7:2];
                pend.ap = (ca[10] === 1'b0);
                pend.wr_p = (ca[11] === 1'b1);
                pend.mra = first[12:5];
                pend.op = ca[7:0];
            end
            mon_port.write(pend);
        endfunction:second_half

    endclass:ddr5_sampler

    // Used by ddr5_env: the passive agent of the command and data port, a monitor and no driver.
    class ddr5_tap extends base_tap #(ddr5_sampler, ddr5_config);

        `uvm_component_utils(ddr5_tap)

        // Constructs the agent.
        function new (string name = "ddr5_tap", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

    endclass:ddr5_tap

endpackage:ddr5_agent_pkg
