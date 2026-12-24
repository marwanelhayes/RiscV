// Used by soc_env_pkg.
package soc_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import soc_item_pkg::*;

    // Used by soc_env: compares the events of each kind in order, because the kinds reach the core with different delays.
    class soc_scoreboard extends base_scoreboard #(soc_item);

        `uvm_component_utils(soc_scoreboard)

        // Constructs the scoreboard component.
        function new (string name = "soc_scoreboard", uvm_component parent = null);
            super.new(name, parent);
            may_be_idle = 1;
        endfunction:new

        localparam realtime SETTLE = 64 * CLK_PERIOD;

        soc_item act_q [soc_event_t][$];
        soc_item exp_q [soc_event_t][$];

        // Compares the queued events of one kind while both sides have one.
        function void match (soc_event_t kind);
            while(act_q[kind].size() != 0 && exp_q[kind].size() != 0)
                check_one(act_q[kind].pop_front(), exp_q[kind].pop_front());
        endfunction:match

        // Sorts the actual and expected events by kind; reset drops the events in flight.
        virtual task run_phase (uvm_phase phase);
            fork
                forever
                begin
                    soc_item act;
                    actual_fifo.get(act);
                    if(act.Event == EV_RESET)
                    begin
                        act_q.delete();
                        exp_q.delete();
                    end
                    else if(!(act.Event inside {EV_COMMIT, EV_FINISH}))
                    begin
                        act_q[act.Event].push_back(act);
                        match(act.Event);
                    end
                end
                forever
                begin
                    soc_item exp;
                    expected_fifo.get(exp);
                    exp_q[exp.Event].push_back(exp);
                    match(exp.Event);
                end
            join
        endtask:run_phase

        // Reports every event without a partner that is older than the settle time.
        function void check_left (string side, soc_item left [$]);
            foreach(left[i])
                if($realtime - left[i].Stamp > SETTLE)
                    `uvm_error(get_type_name(), {side, " event without a partner: ", left[i].convert2str()})
        endfunction:check_left

        // Fails when an old event has no partner; the tap sends nothing in a system run.
        virtual function void check_phase (uvm_phase phase);
            super.check_phase(phase);
            foreach(act_q[kind])
                check_left("Actual", act_q[kind]);
            foreach(exp_q[kind])
                check_left("Expected", exp_q[kind]);
        endfunction:check_phase

    endclass:soc_scoreboard

endpackage:soc_scoreboard_pkg
