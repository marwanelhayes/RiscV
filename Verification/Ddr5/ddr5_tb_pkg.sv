// Used by ddr5_phy, ddr5_device, ddr5_dfi_sva, ddr5_trace_top and the bench packages.
package ddr5_tb_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef enum {DDR5_DES, DDR5_ACT, DDR5_RD, DDR5_WR, DDR5_REF, DDR5_MRW, DDR5_MPC, DDR5_NOP, DDR5_ILLEGAL} ddr5_cmd_t;

    typedef struct {
        longint R2;
        longint R1;
    } ddr5_mark_t;

    localparam longint unsigned DDR5_TCK_PS = 64'd625;

    // Converts a minimum time to device clocks with the 0.3 percent guard band.
    function automatic int unsigned ddr5_nck(longint unsigned ps, int unsigned min_nck = 0);
        longint unsigned n;
        n = (((ps * 64'd997) / DDR5_TCK_PS) + 64'd1000) / 64'd1000;
        if (n < min_nck)
        begin
            n = min_nck;
        end
        return int'(n);
    endfunction:ddr5_nck

    // Converts a maximum time to device clocks, rounded down.
    function automatic int unsigned ddr5_nck_max(longint unsigned ps);
        return int'(ps / DDR5_TCK_PS);
    endfunction:ddr5_nck_max

    // Returns the command that the first CA word of a selected clock encodes.
    function automatic ddr5_cmd_t ddr5_decode(logic [13:0] ca);
        if (ca[1:0] === 2'b00)
        begin
            return DDR5_ACT;
        end
        // Selects the command from the opcode bits.
        case (ca[4:0])
            5'b00101: return DDR5_MRW;
            5'b01101: return DDR5_WR;
            5'b11101: return DDR5_RD;
            5'b01111: return DDR5_MPC;
            5'b11111: return DDR5_NOP;
            5'b10011:
            begin
                if (ca[10] === 1'b0)
                begin
                    return DDR5_REF;
                end
                return DDR5_ILLEGAL;
            end
            default: return DDR5_ILLEGAL;
        endcase
    endfunction:ddr5_decode

    // Returns 1 for a PRECHARGE command of any scope.
    function automatic bit ddr5_is_pre(logic [13:0] ca);
        return ca[3:0] === 4'b1011;
    endfunction:ddr5_is_pre

    // Returns the device clocks from an earlier command to the CS clock of a one-cycle or two-cycle command.
    function automatic longint ddr5_gap(ddr5_mark_t m, longint t, bit two);
        if (two)
        begin
            return t - m.R2;
        end
        return t - m.R1;
    endfunction:ddr5_gap

endpackage:ddr5_tb_pkg
