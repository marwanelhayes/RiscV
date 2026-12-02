// =============================================================================
// clint_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) of the CLINT, written from RISC-V ACLINT v1.0
// (MSWI, MTIMER) and the card Documentation/Notes/blocks/B7.md (W3a), not from the RTL.
//
// Models:
//   - msip @0x0000: bit 0 is the register, bits 31:1 read 0, MSoftIrq = msip
//   - mtimecmp @0x4000 (lo) / 0x4004 (hi): reset all ones; MTimerIrq = (mtime >= mtimecmp), unsigned 64-bit
//   - mtime @0xBFF8 (lo) / 0xBFFC (hi): reset 0, +1 every TIMEBASE_DIV clocks
//   - APB4 byte strobes: only the strobed bytes of a write change
//   - every other offset reads 0, writes are ignored; PReady = 1, PSlvErr = 0
//
// Choices the spec leaves open (same as the card):
//   - the tick divider counts clocks from reset release; the tick is the TIMEBASE_DIV-th clock
//   - a write to mtime replaces the tick of that clock; a write elsewhere does not
//   - PRData is checked in the access phase of a read
//
// DUT decoupling: one expected item per monitored clock. The expected outputs are
// the state before the clock edge that ends the sampled cycle; the access of the
// sampled cycle then updates the state. rst low resets the model (asynchronous
// reset: the sampled outputs are the reset values).
// =============================================================================
package clint_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import clint_item_pkg::*;

    class clint_predictor extends base_predictor #(clint_item);

        `uvm_component_utils(clint_predictor)

        function new (string name = "clint_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        int unsigned div;               // TIMEBASE_DIV of the DUT (from the top)
        int unsigned clocks;            // clocks since the last tick
        bit          msip;
        logic [63:0] mtimecmp, mtime;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(int)::get(this, "", "TIMEBASE_DIV", div))
                `uvm_fatal(get_type_name(), "TIMEBASE_DIV not set by the top")
            reset_state();
        endfunction:build_phase

        function void reset_state ();
            clocks = 0;
            msip = 1'b0;
            mtimecmp = '1;
            mtime = '0;
        endfunction:reset_state

        // Register read value at a word-aligned offset
        function logic [31:0] read_reg (logic [15:0] addr);
            case (addr)
                16'h0000: return {31'b0, msip};
                16'h4000: return mtimecmp[31:0];
                16'h4004: return mtimecmp[63:32];
                16'hBFF8: return mtime[31:0];
                16'hBFFC: return mtime[63:32];
                default:  return 32'h0;
            endcase
        endfunction:read_reg

        function logic [31:0] merge (logic [31:0] old_v, logic [31:0] new_v, logic [3:0] strb);
            logic [31:0] r = old_v;
            for (int b = 0; b < 4; b++)
                if (strb[b])
                    r[8*b +: 8] = new_v[8*b +: 8];
            return r;
        endfunction:merge

        virtual function void write (clint_item t);
            clint_item e = clint_item::type_id::create("exp");
            bit access, mtime_written;
            bit tick;
            e.copy_inputs(t);
            if(!t.rst)
                reset_state();
            e.MTime = mtime;
            e.MTimerIrq = (mtime >= mtimecmp);
            e.MSoftIrq = msip;
            e.PReady = 1'b1;
            e.PSlvErr = 1'b0;
            access = t.rst && t.PSel && t.PEnable;
            if(access && !t.PWrite)
            begin
                e.chk_rdata = 1;
                e.PRData = read_reg(t.PAddr);
            end
            exp_port.write(e);

            // State update at the clock edge that ends the sampled cycle
            if(!t.rst)
                return;
            tick = (clocks == div - 1);
            clocks = tick ? 0 : clocks + 1;
            mtime_written = 0;
            if(access && t.PWrite)
            begin
                case (t.PAddr)
                    16'h0000:
                    begin
                        if(t.PStrb[0])
                            msip = t.PWData[0];
                    end
                    16'h4000: mtimecmp[31:0] = merge(mtimecmp[31:0], t.PWData, t.PStrb);
                    16'h4004: mtimecmp[63:32] = merge(mtimecmp[63:32], t.PWData, t.PStrb);
                    16'hBFF8:
                    begin
                        mtime[31:0] = merge(mtime[31:0], t.PWData, t.PStrb);
                        mtime_written = 1;
                    end
                    16'hBFFC:
                    begin
                        mtime[63:32] = merge(mtime[63:32], t.PWData, t.PStrb);
                        mtime_written = 1;
                    end
                    default: ;
                endcase
            end
            if(tick && !mtime_written)
                mtime = mtime + 64'd1;
        endfunction:write

    endclass:clint_predictor

endpackage:clint_predictor_pkg
