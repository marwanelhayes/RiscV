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

    // Used by flp_test_pkg as the directed value sequence after flp_directed_seq.
    class flp_value_seq extends flp_directed_seq;

        `uvm_object_utils(flp_value_seq)

        // Constructs the flp_value_seq object with its name.
        function new (string name = "flp_value_seq");
            super.new(name);
        endfunction:new

        localparam logic [31:0] BOXED = 32'hFFFF_FFFF;
        localparam fpu_operation_t FUSED [4] = '{FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};

        // Returns the register value that holds v in format f.
        function logic [63:0] in_reg(flp_t f, logic [63:0] v);
            return (f == SINGLE) ? {BOXED, v[31:0]} : v;
        endfunction:in_reg

        // Returns 2**e, or -(2**e) when s is set, in format f.
        function logic [63:0] pow2(flp_t f, int e, bit s = 0);
            return in_reg(f, fp_pack(f, s, 64'(fp_bias(f) + e), 64'd0));
        endfunction:pow2

        // Runs one request with full register values to its result.
        task run(fpu_operation_t op, flp_t f, round_mode_t rm, logic [63:0] a, logic [63:0] b = '0, logic [63:0] c = '0, logic [63:0] i = '0);
            load(op, f, a, b);
            item.InC        = c;
            item.IntA       = FINAL_DATA_WIDTH'(i);
            item.round_mode = rm;
            tick(1, 1, 0);
            transfer(0);
        endtask:run

        // Runs exact ties and inexact values in the five modes through the arithmetic and conversion operations.
        task round_modes();
            logic [63:0] odd, half, tie, whole;
            flp_t        f;
            round_mode_t rm;
            for (int k = 0; k < 20; k++)
            begin
                f    = k[0] ? DOUBLE : SINGLE;
                rm   = round_mode_t'(k / 4);
                odd  = pow2(f, 0, k[1]) | 64'd1;
                half = pow2(f, -fp_fbits(f) - 1, k[1]);
                run(FADD_S, f, rm, pow2(f, 0, k[1]), half);
                check_fp(pow2(f, 0, k[1]) | 64'((rm == RMM) || (rm == (k[1] ? RDN : RUP))), 5'h01);
                run(FADD_S, f, rm, odd, half);
                run(FSUB_S, f, rm, odd, half);
                run(FMUL_S, f, rm, odd, pow2(f, 0) | (64'd1 << (fp_fbits(f) - 1)));
                run(FDIV_S, f, rm, odd, pow2(f, 1) | (64'd1 << (fp_fbits(f) - 1)));
                run(FSQRT_S, f, rm, pow2(f, 1));
                foreach (FUSED[o])
                    run(FUSED[o], f, rm, odd, pow2(f, 0) | (64'd1 << (fp_fbits(f) - 1)), in_reg(f, 64'd0));
                for (int n = 0; n < 4; n++)
                begin
                    tie   = pow2(f, n, k[1]) + ((n == 0) ? (64'd1 << (fp_fbits(f) - 1)) : (64'd1 << (fp_fbits(f) - n - 1)));
                    whole = (64'd1 << (fp_fbits(f) + 1)) + 64'(2*n + 1);
                    if (k[1])
                        whole = -whole;
                    run(FCVT_W_S, f, rm, tie);
                    run(FCVT_WU_S, f, rm, tie);
                    run(FCVT_S_W, f, rm, 64'd0, 64'd0, 64'd0, whole);
                    run(FCVT_S_WU, f, rm, 64'd0, 64'd0, 64'd0, whole);
                    if (FINAL_DATA_WIDTH == 64)
                    begin
                        run(FCVT_L_S, f, rm, tie);
                        run(FCVT_LU_S, f, rm, tie);
                        run(FCVT_S_L, f, rm, 64'd0, 64'd0, 64'd0, whole);
                        run(FCVT_S_LU, f, rm, 64'd0, 64'd0, 64'd0, whole);
                    end
                    run(FCVT_S_D, SINGLE, rm, pow2(DOUBLE, n, k[1]) | (64'(2*n + 1) << 28));
                end
            end
        endtask:round_modes

        // Breaks the NaN box of one single operand at a time and checks that the operation reads the canonical NaN.
        task box_check();
            logic [31:0]    upper [3] = '{32'h0000_0000, 32'hFFFF_FFFE, 32'h7FFF_FFFF};
            logic [63:0]    v [3];
            fpu_operation_t op;
            for (int o = 0; o <= int'(FCVT_D_S); o++)
            begin
                op = fpu_operation_t'(o);
                if (op == FCVT_S_D || !unboxes_a(op) || (FINAL_DATA_WIDTH == 32 && op inside {FCVT_L_S, FCVT_LU_S}))
                    continue;
                for (int s = 0; s < 3; s++)
                begin
                    if ((s == 1 && !reads_fpr_b(op)) || (s == 2 && !reads_fpr_c(op)))
                        continue;
                    foreach (upper[u])
                    begin
                        v    = '{3{pow2(SINGLE, 0)}};
                        v[s] = {upper[u], 32'h3F80_0000};
                        run(op, (op == FCVT_D_S) ? DOUBLE : SINGLE, RNE, v[0], v[1], v[2]);
                        if (op inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S})
                            check_fp({BOXED, 32'h7FC0_0000}, 5'h00);
                        if (op inside {FMIN_S, FMAX_S})
                            check_fp(pow2(SINGLE, 0), 5'h00);
                        if (op == FCVT_D_S)
                            check_fp(64'h7FF8_0000_0000_0000, 5'h00);
                        if (op == FCLASS_S && got_int !== FINAL_DATA_WIDTH'(10'h200))
                            `uvm_error(get_type_name(), $sformatf("FCLASS.S of an unboxed value got %h", got_int))
                    end
                end
            end
            foreach (upper[u])
            begin
                run(FMV_X_S, SINGLE, RNE, {upper[u], 32'hBF80_0001});
                if (got_int !== FINAL_DATA_WIDTH'($signed(32'hBF80_0001)))
                    `uvm_error(get_type_name(), $sformatf("FMV.X.W of an unboxed value got %h", got_int))
            end
            run(FCVT_S_D, SINGLE, RNE, 64'h4000_0000_0000_0000);
            check_fp(64'hFFFF_FFFF_4000_0000, 5'h00);
        endtask:box_check

        // Runs every sign combination of zero operands and of exact cancellation, and infinity times zero with a quiet NaN addend.
        task zero_signs();
            logic [63:0] z [2], one [2];
            flp_t        f;
            round_mode_t rm;
            for (int k = 0; k < 80; k++)
            begin
                f   = k[3] ? DOUBLE : SINGLE;
                rm  = round_mode_t'(k / 16);
                z   = '{in_reg(f, fp_zero(f, 0)), in_reg(f, fp_zero(f, 1))};
                one = '{pow2(f, 0, 0), pow2(f, 0, 1)};
                run(FADD_S, f, rm, z[k[0]], z[k[1]]);
                check_fp((k[0] == k[1]) ? z[k[0]] : z[rm == RDN], 5'h00);
                run(FSUB_S, f, rm, z[k[0]], z[k[1]]);
                run(FMUL_S, f, rm, z[k[0]], one[k[1]]);
                check_fp(z[k[0] ^ k[1]], 5'h00);
                run(FADD_S, f, rm, one[k[0]], one[k[1]]);
                run(FSUB_S, f, rm, one[k[0]], one[k[1]]);
                foreach (FUSED[o])
                begin
                    run(FUSED[o], f, rm, z[k[0]], one[k[1]], z[k[2]]);
                    run(FUSED[o], f, rm, one[k[0]], z[k[1]], z[k[2]]);
                    run(FUSED[o], f, rm, one[k[0]], one[k[1]], one[k[2]]);
                    run(FUSED[o], f, rm, in_reg(f, fp_inf(f, k[0])), z[k[1]], in_reg(f, canon_nan(f)));
                    check_fp(in_reg(f, canon_nan(f)), 5'h10);
                    run(FUSED[o], f, rm, z[k[0]], in_reg(f, fp_inf(f, k[1])), in_reg(f, canon_nan(f)));
                    check_fp(in_reg(f, canon_nan(f)), 5'h10);
                end
            end
        endtask:zero_signs

        // Runs products that need every significand bit with an addend far below, just below and just above the rounding midpoint.
        task fused_once();
            logic [63:0] odd, all, mid;
            flp_t        f;
            round_mode_t rm;
            int          low;
            for (int k = 0; k < 40; k++)
            begin
                f   = k[0] ? DOUBLE : SINGLE;
                rm  = round_mode_t'(k / 8);
                low = -2 * fp_fbits(f);
                odd = pow2(f, 0, k[1]) | 64'd1;
                all = pow2(f, 0) | ((64'd1 << fp_fbits(f)) - 64'd1);
                mid = pow2(f, 0) | (64'd1 << (fp_fbits(f) - 1));
                foreach (FUSED[o])
                begin
                    for (int e = -3; e < 2; e++)
                    begin
                        run(FUSED[o], f, rm, odd, mid, pow2(f, low + e, k[2]));
                        run(FUSED[o], f, rm, all, all, pow2(f, low + e, k[2]));
                    end
                    run(FUSED[o], f, rm, odd, all, pow2(f, 1, k[2]));
                    run(FUSED[o], f, rm, in_reg(f, fp_pack(f, k[1], 64'd1, 64'd1)), pow2(f, -1), in_reg(f, fp_pack(f, k[2], 64'd0, 64'd1)));
                    run(FUSED[o], f, rm, in_reg(f, fp_pack(f, k[1], 64'd1, 64'd1)), pow2(f, low), in_reg(f, fp_pack(f, k[2], 64'd1, 64'd0)));
                end
            end
        endtask:fused_once

        // Divides one and three times the smallest subnormal and checks the known result and flags.
        task div_subnormal();
            flp_t f;
            for (int k = 0; k < 2; k++)
            begin
                f = k[0] ? DOUBLE : SINGLE;
                run(FDIV_S, f, RNE, in_reg(f, 64'd1), pow2(f, 1));
                check_fp(in_reg(f, 64'd0), 5'h03);
                run(FDIV_S, f, RUP, in_reg(f, 64'd1), pow2(f, 1));
                check_fp(in_reg(f, 64'd1), 5'h03);
                run(FDIV_S, f, RNE, in_reg(f, 64'd1), pow2(f, 1) | (64'd1 << (fp_fbits(f) - 1)));
                check_fp(in_reg(f, 64'd0), 5'h03);
                run(FDIV_S, f, RUP, in_reg(f, 64'd1), pow2(f, 1) | (64'd1 << (fp_fbits(f) - 1)));
                check_fp(in_reg(f, 64'd1), 5'h03);
                run(FDIV_S, f, RNE, in_reg(f, 64'd3), pow2(f, 1));
                check_fp(in_reg(f, 64'd2), 5'h03);
                run(FDIV_S, f, RUP, in_reg(f, 64'd3), pow2(f, 1));
                check_fp(in_reg(f, 64'd2), 5'h03);
                run(FDIV_S, f, RNE, in_reg(f, 64'd1), pow2(f, 0));
                check_fp(in_reg(f, 64'd1), 5'h00);
            end
        endtask:div_subnormal

        // Runs a subnormal operand of every leading-zero count, and an effective subtraction that cancels every number of bits.
        task normalize();
            logic [63:0] sub, near;
            flp_t        f;
            for (int k = 0; k < 2; k++)
            begin
                f = k[0] ? DOUBLE : SINGLE;
                for (int n = 0; n < fp_fbits(f); n++)
                begin
                    for (int full = 0; full < 2; full++)
                    begin
                        sub  = in_reg(f, (64'd1 << n) | (full ? (64'd1 << n) - 64'd1 : 64'd0));
                        near = pow2(f, 0) | sub;
                        run(FADD_S, f, RNE, sub, sub);
                        run(FMUL_S, f, RNE, sub, pow2(f, fp_fbits(f)));
                        run(FMUL_S, f, RNE, pow2(f, fp_fbits(f)) | 64'd1, sub);
                        run(FDIV_S, f, RNE, sub, pow2(f, -fp_fbits(f)) | 64'd1);
                        run(FDIV_S, f, RNE, pow2(f, -fp_fbits(f)), sub);
                        run(FSQRT_S, f, RNE, sub);
                        run(FMADD_S, f, RNE, sub, pow2(f, fp_fbits(f)), sub);
                        run(FMSUB_S, f, RNE, pow2(f, fp_fbits(f)), sub, sub);
                        run(FSUB_S, f, RNE, near, pow2(f, 0));
                        run(FMSUB_S, f, RNE, near, pow2(f, 0), pow2(f, 0));
                        run(k[0] ? FCVT_S_D : FCVT_D_S, k[0] ? SINGLE : DOUBLE, RNE, sub);
                        run(FCVT_S_D, SINGLE, RNE, pow2(DOUBLE, -127 - (n % 25), full[0]) | 64'd1);
                    end
                end
            end
        endtask:normalize

        // Runs dense and sparse significands, binade edges, near-equal operands and every exponent gap up to past the significand.
        task patterns();
            logic [63:0] p [8], a, b, ones;
            flp_t        f;
            for (int k = 0; k < 2; k++)
            begin
                f    = k[0] ? DOUBLE : SINGLE;
                ones = (64'd1 << fp_fbits(f)) - 64'd1;
                p    = '{64'd0, 64'd1, ones, ones - 64'd1, 64'd1 << (fp_fbits(f) - 1), 64'h5555_5555_5555_5555 & ones,
                         64'hAAAA_AAAA_AAAA_AAAA & ones, ones >> (fp_fbits(f) / 2)};
                foreach (p[i])
                begin
                    run(FSQRT_S, f, RNE, pow2(f, i % 2) | p[i]);
                    foreach (p[j])
                    begin
                        a = pow2(f, 0) | p[i];
                        b = pow2(f, -(j % 2)) | p[j];
                        run(FMUL_S, f, RNE, a, b);
                        run(FDIV_S, f, RNE, a, b);
                        run(FADD_S, f, RNE, a, b);
                        run(FSUB_S, f, RNE, a, b);
                        run(FMADD_S, f, RUP, a, b, pow2(f, -fp_fbits(f)) | p[j]);
                        run(FMSUB_S, f, RNE, a, b, a);
                        run(FNMSUB_S, f, RDN, a, b, b);
                    end
                    run(FSUB_S, f, RNE, a, a + 64'd1);
                    run(FSUB_S, f, RNE, a + 64'd1, a);
                    run(FSUB_S, f, RNE, a, a);
                    for (int gap = 0; gap <= 2 * fp_fbits(f) + 4; gap++)
                    begin
                        run(FADD_S, f, RNE, pow2(f, 0), pow2(f, -gap) | p[i]);
                        run(FSUB_S, f, RNE, pow2(f, 0), pow2(f, -gap) | p[i]);
                        run(FMSUB_S, f, RNE, pow2(f, 0) | p[i], pow2(f, 0) | p[i], pow2(f, -gap) | p[i]);
                        run(FMSUB_S, f, RNE, pow2(f, -gap) | p[i], pow2(f, 0) | p[i], pow2(f, 0) | p[i]);
                    end
                    run(FADD_S, f, RNE, pow2(f, fp_bias(f)) | p[i], pow2(f, 1 - fp_bias(f)) | p[i]);
                end
            end
        endtask:patterns

        // Kills an operation by reset in each cycle of its life up to the response, and checks that it gives no result and that the next one is correct.
        task kill_sweep();
            fpu_operation_t op [5] = '{FDIV_S, FSQRT_S, FMADD_S, FADD_S, FCVT_W_S};
            int             earlier;
            bit             last;
            foreach (op[o])
            begin
                last = 0;
                for (int n = 0; !last; n++)
                begin
                    load(op[o], DOUBLE, 64'h4008000000000001, 64'h3FF8000000000001);
                    item.InC = 64'h3FF0000000000000;
                    earlier = transfers;
                    tick(1, 1, 1);
                    repeat (n)
                        tick(1, 0, 1);
                    last = vif.done;
                    tick(0, 0, 1);
                    idle(90);
                    if (transfers != earlier)
                        `uvm_error(get_type_name(), $sformatf("%s killed after %0d cycles gave a result", op[o].name(), n))
                    run(FDIV_S, DOUBLE, RNE, 64'h4018000000000000, 64'h4000000000000000);
                    check_fp(64'h4008000000000000, 5'h00);
                    if (n > 100)
                        `uvm_fatal(get_type_name(), "No done for a directed request")
                end
            end
        endtask:kill_sweep

        // Compares every line of the TestFloat file, when the run gives one: operation, format, mode, operands, result and flags.
        task testfloat();
            string       file;
            int          fd, op, fmt, rm, count;
            logic [63:0] a, b, c, result;
            logic [4:0]  flags;
            if (!$value$plusargs("TESTFLOAT=%s", file))
            begin
                `uvm_info(get_type_name(), "no TestFloat vectors given", UVM_LOW)
                return;
            end
            fd = $fopen(file, "r");
            if (fd == 0)
                `uvm_fatal(get_type_name(), {"cannot read ", file})
            while ($fscanf(fd, "%d %d %d %h %h %h %h %h", op, fmt, rm, a, b, c, result, flags) == 8)
            begin
                if (FINAL_DATA_WIDTH == 32 && fpu_operation_t'(op) inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU})
                    continue;
                run(fpu_operation_t'(op), flp_t'(fmt), round_mode_t'(rm), a, b, c, a);
                if (is_int_op(fpu_operation_t'(op)) ? ({got_int, got_flags} !== {FINAL_DATA_WIDTH'(result), flags})
                                                    : ({got_result, got_flags} !== {result, flags}))
                    `uvm_error(get_type_name(), $sformatf("TestFloat %s fmt %0d mode %0d %h %h %h expected %h flags %h got %h %h flags %h",
                        fpu_operation_t'(op), fmt, rm, a, b, c, result, flags, got_result, got_int, got_flags))
                count++;
            end
            $fclose(fd);
            if (count < 50_000)
                `uvm_error(get_type_name(), $sformatf("only %0d TestFloat vectors", count))
            `uvm_info(get_type_name(), $sformatf("%0d TestFloat vectors", count), UVM_LOW)
            `uvm_info("DIRECTED", "DIRECTED flp_testfloat", UVM_LOW)
        endtask:testfloat

        // Runs the named directed groups.
        virtual task body ();
            item = flp_item::type_id::create("item");
            idle(100);
            round_modes();
            `uvm_info("DIRECTED", "DIRECTED flp_round_modes", UVM_LOW)
            box_check();
            `uvm_info("DIRECTED", "DIRECTED flp_box_check", UVM_LOW)
            zero_signs();
            `uvm_info("DIRECTED", "DIRECTED flp_zero_signs", UVM_LOW)
            fused_once();
            `uvm_info("DIRECTED", "DIRECTED flp_fused_once", UVM_LOW)
            div_subnormal();
            `uvm_info("DIRECTED", "DIRECTED flp_div_subnormal", UVM_LOW)
            normalize();
            `uvm_info("DIRECTED", "DIRECTED flp_normalize", UVM_LOW)
            patterns();
            `uvm_info("DIRECTED", "DIRECTED flp_patterns", UVM_LOW)
            kill_sweep();
            `uvm_info("DIRECTED", "DIRECTED flp_kill_sweep", UVM_LOW)
            testfloat();
            idle(3);
        endtask:body

    endclass:flp_value_seq

endpackage:flp_seq_pkg
