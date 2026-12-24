// Used by risc_test_pkg.
package risc_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import base_vseq_pkg::*;
    import irq_item_pkg::*;

    // Used by risc_test and risc_vseq: one handle per active agent.
    class risc_vsequencer extends base_vsequencer;

        `uvm_component_utils(risc_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "risc_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(irq_item) irq_sqr;

    endclass:risc_vsequencer

    // Used by risc_test: random interrupt pulses during the whole program.
    class risc_vseq extends base_vseq #(risc_vsequencer);

        `uvm_object_utils(risc_vseq)

        // Constructs the virtual sequence.
        function new (string name = "risc_vseq");
            super.new(name);
        endfunction:new

        bit stop;

        // Lets a random gap pass, then drives one or more of the four core lines as a pulse that ends by itself.
        virtual task body ();
            irq_item it;
            while(!stop)
            begin
                idle($urandom_range(8, 40));
                it = irq_item::type_id::create("it");
                it.HoldProb.constraint_mode(0);
                if(!it.randomize() with {Lines[31:4] == '0; Count dist {1:=6, [2:4]:/2}; Delay == 0; Hold dist {[1:8]:/9, [9:24]:/1};})
                    `uvm_error(get_type_name(), "Interrupt randomization failed")
                send_on(p_sequencer.irq_sqr, it);
            end
        endtask:body

    endclass:risc_vseq

endpackage:risc_seq_pkg
