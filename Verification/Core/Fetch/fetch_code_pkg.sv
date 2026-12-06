// =============================================================================
// fetch_code_pkg.sv
// -----------------------------------------------------------------------------
// Code placement of the fetch environment (fetch_top only; risc_top runs the
// program as built).
//
// Instruction lengths are 16 or 32 bits (Unpriv §1.5, §27.1): a 32-bit
// instruction at an address with bit 1 set straddles two 4-byte grains. The
// generated program image is short, so the environment overlays a straddling
// instruction (ADDI x0, x0, 0 at E - 2) on the ROM at
//   - every page boundary E of the RAM (4 KiB pages, the top of RAM included),
//   - every cache-line boundary E in a window around the first page boundary.
// fetch_top patches the ROM, the memory checker applies the same overlay to
// the expected image, and the item aims PC targets just below these
// boundaries.
// =============================================================================
package fetch_code_pkg;

    import shared_pkg::*;

    localparam int unsigned LINE_BYTES  = CACHE_LINE_WORDS * (FINAL_DATA_WIDTH / 8);
    localparam int unsigned PAGE_BYTES  = 4096;
    localparam int unsigned RAM_BYTES   = 2 ** FINAL_ADDR_WIDTH;
    localparam int unsigned RAM_PAGES   = RAM_BYTES / PAGE_BYTES;
    localparam int unsigned WINDOW      = 256;                          // line boundaries this far either side of the first page boundary
    localparam int unsigned WINDOW_BASE = PAGE_BYTES - WINDOW;
    localparam int unsigned LINE_SLOTS  = 2 * WINDOW / LINE_BYTES;
    localparam logic [15:0] STRADDLE_LO = 16'h0013;                     // low parcel of ADDI x0, x0, 0: bits [1:0] = 11 mark a 32-bit instruction
    localparam logic [15:0] STRADDLE_HI = 16'h0000;                     // its upper parcel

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
