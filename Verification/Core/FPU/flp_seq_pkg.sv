// Used by flp_test_pkg.
package flp_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import flp_item_pkg::*;
    import flp_ref_pkg::*;

    // Used by flp_test_pkg.
    class flp_seq extends base_seq #(flp_item);

        `uvm_object_utils(flp_seq)

        // Constructs the flp_seq object with its name.
        function new (string name = "flp_seq");
            super.new(name);
            num_items = 1_000_000;
            void'($value$plusargs("FLP_ITEMS=%d", num_items));
        endfunction:new

        // Returns a random IEEE corner value of format f, such as signed zeros, infinities and NaNs.
        function logic [63:0] corner_value(flp_t f);
            logic        s;
            int unsigned k;
            int          bias;
            int          fb;
            s    = $urandom_range(0, 1);
            bias = fp_bias(f);
            fb   = fp_fbits(f);
            // Selects one corner-value class at random for the format.
            case($urandom_range(0, 10))
                0: return fp_zero(f, s);
                1: return fp_inf(f, s);
                2: return fp_pack(f, s, fp_ones(f), (64'd1 << (fb-1)) | (flp_item::rand_frac(f) >> 1));
                3: return fp_pack(f, s, fp_ones(f), (flp_item::rand_frac(f) >> 1) | 64'd1);
                4: return fp_pack(f, s, 64'd0, flp_item::rand_frac(f) | 64'd1);
                5: return fp_pack(f, s, 64'd1, flp_item::rand_frac(f));
                6: return fp_pack(f, s, fp_ones(f) - 64'd1, flp_item::rand_frac(f));
                7: return fp_pack(f, s, 64'(bias + $urandom_range(0, 30)), 64'd0);
                8: return fp_pack(f, s, 64'(bias + fb), 64'($urandom_range(0, 7)));
                9: begin
                       k = $urandom_range(0, fb - 1);
                       return fp_pack(f, s, 64'd0, (64'd1 << k) | (flp_item::rand_frac(f) & ((64'd1 << k) - 64'd1)));
                   end
                default: return fp_pack(f, s, 64'($urandom_range(bias - 27, bias + 33)), flp_item::rand_frac(f));
            endcase
        endfunction:corner_value

        // Randomizes the item and biases its operands toward IEEE corner values.
        virtual function bit randomize_item ();
            flp_t af;
            int unsigned e;
            if(!item.randomize())
                return 0;
            if(item.kind != K_RANDOM)
                return 1;
            af = item.a_fmt();
            if($urandom_range(0, 99) < 30)
                item.InA = corner_value(af);
            if($urandom_range(0, 99) < 30)
                item.InB = corner_value(item.Fmt);
            if($urandom_range(0, 99) < 30)
                item.InC = corner_value(item.Fmt);
            if($urandom_range(0, 99) < 10)
                item.InB = item.InA ^ $urandom_range(0, 3);
            if($urandom_range(0, 99) < 5)
            begin
                e = $urandom_range(fp_bias(item.Fmt) - 87, fp_bias(item.Fmt) + 93);
                item.InA = fp_pack(item.Fmt, 1'($urandom), 64'(e), 64'd0);
                item.InB = fp_pack(item.Fmt, 1'($urandom), 64'(e - $urandom_range(20, 30)), flp_item::rand_frac(item.Fmt));
                if($urandom_range(0, 1))
                    {item.InA, item.InB} = {item.InB, item.InA};
            end
            item.rebox();
            return 1;
        endfunction:randomize_item

    endclass:flp_seq

    // Used by flp_test_pkg.
    class flp_directed_seq extends uvm_sequence #(flp_item);

        `uvm_object_utils(flp_directed_seq)

        // Constructs the flp_directed_seq object with its name.
        function new (string name = "flp_directed_seq");
            super.new(name);
        endfunction:new

        virtual flp_interface             vif;
        flp_item                          item;
        int                               accepts;
        int                               transfers;
        logic [63:0]                      got_result;
        logic [FINAL_DATA_WIDTH-1:0]      got_int;
        fflags_t                          got_flags;

        // Drives one cycle and counts the acceptance and the result transfer that the next clock edge performs.
        task tick(bit rst, bit valid, bit hold);
            item.rst   = rst;
            item.valid = valid;
            item.hold  = hold;
            start_item(item);
            finish_item(item);
            @(negedge vif.clk);
            if(rst && vif.Accept)
                accepts++;
            if(rst && vif.done && !hold)
            begin
                transfers++;
                got_result = vif.Result;
                got_int    = vif.IntResult;
                got_flags  = vif.Fflags;
            end
        endtask:tick

        // Sets the request fields that the following cycles present.
        function void load(fpu_operation_t op, flp_t fmt, logic [63:0] a, logic [63:0] b);
            item.operation  = op;
            item.Fmt        = fmt;
            item.InA        = a;
            item.InB        = b;
            item.InC        = '0;
            item.IntA       = '0;
            item.round_mode = RNE;
        endfunction:load

        // Runs idle cycles with no request and no stall.
        task idle(int cycles);
            repeat (cycles)
                tick(1, 0, 0);
        endtask:idle

        // Stalls the consumer until the unit reports done.
        task wait_done(bit valid);
            int cycles;
            cycles = 0;
            do
            begin
                tick(1, valid, 1);
                if(++cycles > 100)
                    `uvm_fatal(get_type_name(), "No done for a directed request")
            end
            while (!vif.done);
        endtask:wait_done

        // Runs with the stall released until one more result is transferred.
        task transfer(bit valid);
            int start_count;
            int cycles;
            start_count = transfers;
            cycles = 0;
            while (transfers == start_count)
            begin
                tick(1, valid, 0);
                if(++cycles > 100)
                    `uvm_fatal(get_type_name(), "No result transfer for a directed request")
            end
        endtask:transfer

        // Compares the last transferred floating-point result and flags with the given values.
        function void check_fp(logic [63:0] bits, logic [4:0] flags);
            if({got_result, got_flags} !== {bits, flags})
                `uvm_error(get_type_name(), $sformatf("expected %h flags %h got %h flags %h", bits, flags, got_result, got_flags))
        endfunction:check_fp

        // Runs the reset and held-request scenarios.
        virtual task body ();
            item = flp_item::type_id::create("item");
            load(FDIV_S, DOUBLE, 64'h4018000000000000, 64'h4000000000000000);
            idle(100);

            tick(0, 0, 0);
            idle(100);
            load(FCVT_W_S, SINGLE, 64'hFFFFFFFF40400000, 64'h0);
            tick(1, 1, 0);
            transfer(0);
            if({got_int, got_flags} !== {FINAL_DATA_WIDTH'(3), 5'h00})
                `uvm_error(get_type_name(), $sformatf("FCVT.W.S of 3.0 got %h flags %h", got_int, got_flags))
            idle(1);
            tick(0, 0, 0);
            idle(100);
            load(FDIV_S, SINGLE, 64'hFFFFFFFF3F800000, 64'hFFFFFFFF40400000);
            tick(1, 1, 0);
            transfer(0);
            check_fp(64'hFFFFFFFF3EAAAAAB, 5'h01);
            idle(1);
            tick(0, 0, 0);
            idle(100);
            `uvm_info("DIRECTED", "DIRECTED flp_reset_idle", UVM_LOW)

            accepts   = 0;
            transfers = 0;
            load(FDIV_S, DOUBLE, 64'h4018000000000000, 64'h4000000000000000);
            tick(1, 1, 1);
            load(FDIV_S, SINGLE, 64'hFFFFFFFF3F800000, 64'hFFFFFFFF40400000);
            wait_done(1);
            repeat (3)
                tick(1, 1, 1);
            transfer(1);
            check_fp(64'h4008000000000000, 5'h00);
            transfer(1);
            check_fp(64'hFFFFFFFF3EAAAAAB, 5'h01);
            idle(100);
            if(accepts != 2 || transfers != 2)
                `uvm_error(get_type_name(), $sformatf("two held requests gave %0d acceptances and %0d results", accepts, transfers))
            `uvm_info("DIRECTED", "DIRECTED flp_held_request", UVM_LOW)

            tick(1, 1, 0);
            tick(1, 1, 0);
            tick(0, 0, 0);
            idle(100);
            load(FDIV_S, DOUBLE, 64'h4018000000000000, 64'h4000000000000000);
            tick(1, 1, 0);
            transfer(0);
            check_fp(64'h4008000000000000, 5'h00);
            idle(1);

            load(FDIV_S, SINGLE, 64'hFFFFFFFF3F800000, 64'hFFFFFFFF40400000);
            tick(0, 1, 0);
            idle(100);
            tick(1, 1, 0);
            transfer(0);
            check_fp(64'hFFFFFFFF3EAAAAAB, 5'h01);
            idle(1);

            tick(1, 1, 1);
            wait_done(0);
            tick(0, 0, 1);
            tick(1, 0, 1);
            idle(100);
            load(FDIV_S, DOUBLE, 64'h4018000000000000, 64'h4000000000000000);
            tick(1, 1, 0);
            transfer(0);
            check_fp(64'h4008000000000000, 5'h00);
            idle(1);
            `uvm_info("DIRECTED", "DIRECTED flp_reset_busy", UVM_LOW)
        endtask:body

    endclass:flp_directed_seq

endpackage:flp_seq_pkg
