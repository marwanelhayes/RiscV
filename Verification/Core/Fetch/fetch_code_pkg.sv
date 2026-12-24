// Used by fetch_item_pkg, fetch_subscriber_pkg and fetch_mem_checker_pkg.
package fetch_code_pkg;

    import shared_pkg::*;

    localparam int unsigned LINE_BYTES  = CACHE_LINE_WORDS * (FINAL_DATA_WIDTH / 8);
    localparam int unsigned PAGE_BYTES  = 4096;
    localparam int unsigned RAM_BYTES   = 2 ** FINAL_ADDR_WIDTH;
    localparam int unsigned RAM_PAGES   = RAM_BYTES / PAGE_BYTES;
    localparam int unsigned WINDOW      = 256;
    localparam int unsigned WINDOW_BASE = PAGE_BYTES - WINDOW;
    localparam int unsigned LINE_SLOTS  = 2 * WINDOW / LINE_BYTES;
    localparam logic [15:0] STRADDLE_LO = 16'h0013;
    localparam logic [15:0] STRADDLE_HI = 16'h0000;
    localparam logic [63:0] IO_BASE     = 64'(RAM_BYTES);
    localparam logic [63:0] IO_LIMIT    = IO_BASE + 64'(16 * PAGE_BYTES);

    // E is a straddle boundary: the instruction at E - 2 ends in the grain at E
    function automatic bit boundary (int unsigned e);
        if ((e == 0) || (e > RAM_BYTES))
        begin
            return 1'b0;
        end
        if ((e % PAGE_BYTES) == 0)
        begin
            return 1'b1;
        end
        return ((e % LINE_BYTES) == 0) && (e >= WINDOW_BASE) && (e <= (PAGE_BYTES + WINDOW));
    endfunction:boundary

    // 32-bit word w of the ROM image with the overlay applied
    function automatic logic [31:0] overlay (int unsigned w, logic [31:0] raw);
        logic [31:0] word;
        word = raw;
        if (boundary(4 * w))
        begin
            word[15:0] = STRADDLE_HI;
        end
        if (boundary(4 * (w + 1)))
        begin
            word[31:16] = STRADDLE_LO;
        end
        return word;
    endfunction:overlay

endpackage:fetch_code_pkg
