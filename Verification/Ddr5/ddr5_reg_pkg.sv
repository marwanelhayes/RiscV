// Used by ddr5_predictor_pkg, ddr5_scoreboard_pkg, ddr5_subscriber_pkg and ddr5_vseq_pkg.
package ddr5_reg_pkg;

    localparam bit [11:0] R_CTRL    = 12'h000;
    localparam bit [11:0] R_STATUS  = 12'h004;
    localparam bit [11:0] R_REFRESH = 12'h008;
    localparam bit [11:0] R_TINIT1  = 12'h010;
    localparam bit [11:0] R_TINIT3  = 12'h014;
    localparam bit [11:0] R_TINIT4  = 12'h018;
    localparam bit [11:0] R_TXPR    = 12'h01C;
    localparam bit [11:0] R_TMRW    = 12'h020;
    localparam bit [11:0] R_TMRD    = 12'h024;
    localparam bit [11:0] R_TZQCAL  = 12'h028;
    localparam bit [11:0] R_TZQLAT  = 12'h02C;
    localparam bit [11:0] R_TDLLK   = 12'h030;
    localparam bit [11:0] R_TRCD    = 12'h040;
    localparam bit [11:0] R_TRC     = 12'h044;
    localparam bit [11:0] R_TRDA    = 12'h048;
    localparam bit [11:0] R_TWRA    = 12'h04C;
    localparam bit [11:0] R_TWTRL   = 12'h050;
    localparam bit [11:0] R_TWTRS   = 12'h054;
    localparam bit [11:0] R_TRFC1   = 12'h058;
    localparam bit [11:0] R_TREFI   = 12'h05C;

    localparam int R_COUNT = 20;
    localparam bit [11:0] R_ALL [R_COUNT] = '{R_CTRL, R_STATUS, R_REFRESH, R_TINIT1, R_TINIT3, R_TINIT4, R_TXPR, R_TMRW, R_TMRD,
                                             R_TZQCAL, R_TZQLAT, R_TDLLK, R_TRCD, R_TRC, R_TRDA, R_TWRA, R_TWTRL, R_TWTRS,
                                             R_TRFC1, R_TREFI};
    localparam int R_BITS [R_COUNT] = '{1, 0, 1, 21, 21, 21, 9, 5, 5, 9, 5, 9, 6, 6, 6, 6, 6, 6, 9, 12};
    localparam int R_RESET [R_COUNT] = '{0, 0, 0, 80000, 1600000, 800, 119, 2, 7, 401, 13, 257, 7, 20, 10, 27, 12, 9, 118, 780};

    // Used by ddr5_predictor as the register model; STATUS has no stored value.
    class ddr5_reg_model;

        bit [31:0] val [bit [11:0]];
        bit [31:0] bits [bit [11:0]];

        // Builds the model with the reset values.
        function new ();
            reset();
        endfunction:new

        // Sets every register to its reset value.
        function void reset ();
            for (int i = 0; i < R_COUNT; i++)
            begin
                val[R_ALL[i]] = 32'(R_RESET[i]);
                bits[R_ALL[i]] = 32'((64'd1 << R_BITS[i]) - 1);
            end
        endfunction:reset

        // Returns whether software has written Start.
        function bit started ();
            return val[R_CTRL][0];
        endfunction:started

        // Applies one transfer and returns the expected error response and read data.
        function void access (bit write, bit [11:0] addr, bit [31:0] wdata, bit [3:0] strb, output bit err, output bit [31:0] rdata);
            bit [31:0] next;
            err = (addr[1:0] != 2'b00) || !val.exists(addr);
            rdata = '0;
            if (!err && write && (addr == R_STATUS || (started() && addr != R_REFRESH)))
                err = 1'b1;
            if (err)
                return;
            if (!write)
            begin
                rdata = val[addr];
                return;
            end
            next = val[addr];
            for (int b = 0; b < 4; b++)
            begin
                if (strb[b])
                    next[8*b +: 8] = wdata[8*b +: 8];
            end
            val[addr] = next & bits[addr];
        endfunction:access

    endclass:ddr5_reg_model

endpackage:ddr5_reg_pkg
