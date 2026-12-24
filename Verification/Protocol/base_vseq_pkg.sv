// Used by the block sequence and environment packages with more than one agent.
package base_vseq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clock_item_pkg::*;

    // Used by the block virtual sequencers as the base class: one sequencer handle per active agent.
    class base_vsequencer extends uvm_sequencer;

        `uvm_component_utils(base_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "base_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(clock_item) clk_sqr;

    endclass:base_vsequencer

    // Used by the block virtual sequences as the base class.
    class base_vseq #(type VSQR = base_vsequencer) extends uvm_sequence;

        `uvm_object_param_utils(base_vseq #(VSQR))
        `uvm_declare_p_sequencer(VSQR)

        // Constructs the virtual sequence with the given name.
        function new (string name = "base_vseq");
            super.new(name);
        endfunction:new

        int unsigned num_items;

        // Sends one prepared item on the sequencer of an agent and returns when the driver is done.
        task send_on (uvm_sequencer_base sqr, uvm_sequence_item it);
            start_item(it, -1, sqr);
            finish_item(it);
        endtask:send_on

        // Lets n clock cycles pass with reset released, and sets the slow tick ratio when one is given.
        task idle (int unsigned n = 1, int unsigned ratio = 0);
            clock_item it = clock_item::type_id::create("it");
            it.Cycles = n;
            it.Ratio = ratio;
            send_on(p_sequencer.clk_sqr, it);
        endtask:idle

        // Holds reset for n clock cycles, or for a random short time when n is 0, from the next clock edge or at once after a skew in ns.
        task reset (int unsigned n = 0, bit at_once = 0, int unsigned skew = 0);
            clock_item it = clock_item::type_id::create("it");
            if(!it.randomize() with {rst == 1'b0;})
                `uvm_error(get_type_name(), "Reset randomization failed")
            if(n != 0)
                it.Cycles = n;
            it.Async = at_once;
            it.Skew = skew;
            send_on(p_sequencer.clk_sqr, it);
        endtask:reset

    endclass:base_vseq

endpackage:base_vseq_pkg
