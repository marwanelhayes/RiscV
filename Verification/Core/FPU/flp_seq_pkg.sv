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

endpackage:flp_seq_pkg
