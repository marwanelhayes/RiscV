// Used by ddr5_predictor_pkg, ddr5_scoreboard_pkg and ddr5_vseq_pkg.
package ddr5_mem_pkg;

    import shared_pkg::*;
    import axi_item_pkg::*;

    // Used by ddr5_predictor as the memory model: one byte for each address that a write has set.
    class ddr5_mem;

        bit [7:0] data [bit [30:0]];

        // Returns the bus-aligned address of beat n and the byte lanes that the beat uses, from the burst pseudocode.
        static function void span (axi_item x, int unsigned n, output bit [30:0] base, output int lo, output int hi);
            bit [31:0] a;
            int unsigned bytes;
            a = 32'(x.beat_addr(n));
            bytes = 1 << x.size;
            base = 31'(a - a % AXI_DB);
            lo = int'(a % AXI_DB);
            hi = int'((a - a % bytes) + bytes - 1 - (a - a % AXI_DB));
        endfunction:span

        // Forgets every byte that the burst can write, so that it is not compared until it is written again.
        function void forget (axi_item x);
            bit [30:0] base;
            int lo;
            int hi;
            if (int'(x.size) > $clog2(AXI_DB))
                return;
            for (int n = 0; n <= x.len; n++)
            begin
                span(x, n, base, lo, hi);
                for (int l = lo; l <= hi; l++)
                begin
                    data.delete(base + 31'(l));
                end
            end
        endfunction:forget

        // Forgets the strobed bytes of one 32-byte block.
        function void forget_block (bit [25:0] block, bit [31:0] mask);
            for (int i = 0; i < 32; i++)
            begin
                if (mask[i])
                    data.delete({block, 5'(i)});
            end
        endfunction:forget_block

    endclass:ddr5_mem

endpackage:ddr5_mem_pkg
