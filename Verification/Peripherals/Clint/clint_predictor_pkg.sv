// Used by clint_env_pkg.
package clint_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import clint_item_pkg::*;

    // Used by clint_env as the reference model of the CLINT registers and timer.
    class clint_predictor extends base_predictor #(clint_item);

        `uvm_component_utils(clint_predictor)

        // Constructs the predictor component.
        function new (string name = "clint_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        bit last_rtc;
        bit [1:0] rises;
        logic [31:0] snap, staged;
        logic [3:0] strobes;
        bit          msip;
        logic [63:0] mtimecmp, mtime;

        // Resets the model state at the build phase.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            reset_state();
        endfunction:build_phase

        // Resets the register, time and split-transfer model state.
        function void reset_state ();
            last_rtc = 1;
            rises = 0;
            snap = 'x;
            staged = 'x;
            strobes = 'x;
            msip = 1'b0;
            mtimecmp = '1;
            mtime = '0;
        endfunction:reset_state

        // Returns the register value at a word-aligned offset.
        function logic [31:0] read_reg (logic [15:0] addr);
            // Selects the register word of the address.
            case (addr)
                16'h0000: return {31'b0, msip};
                16'h4000: return mtimecmp[31:0];
                16'h4004: return mtimecmp[63:32];
                16'hBFF8: return mtime[31:0];
                16'hBFFC: return mtime[63:32];
                default:  return 32'h0;
            endcase
        endfunction:read_reg

        // Returns old_v with the bytes selected by strb replaced from new_v.
        function logic [31:0] merge (logic [31:0] old_v, logic [31:0] new_v, logic [3:0] strb);
            logic [31:0] r = old_v;
            for (int b = 0; b < 4; b++)
                if (strb[b])
                    r[8*b +: 8] = new_v[8*b +: 8];
            return r;
        endfunction:merge

        // Predicts the CLINT outputs of the sampled item, publishes the expected item and then updates the model.
        virtual function void write (clint_item t);
            clint_item e = clint_item::type_id::create("e");
            logic [15:0] addr = {t.PAddr[15:2], 2'b00};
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
                e.PRData = read_reg(addr);
                if (t.PSplit && addr == 16'hBFF8)
                    snap = mtime[63:32];
                if (t.PSplit && addr == 16'hBFFC)
                    e.PRData = snap;
            end
            exp_port.write(e);

            if(!t.rst)
                return;
            tick = rises[1];
            rises = {rises[0], t.rtc_i && !last_rtc};
            last_rtc = t.rtc_i;
            mtime_written = 0;
            if (access && t.PWrite && t.PSplit && addr inside {16'h4000,16'hBFF8})
            begin
                staged = t.PWData;
                strobes = t.PStrb;
            end
            else if(access && t.PWrite)
            begin
                // Updates the register model of a write by its address.
                case (addr)
                    16'h0000:
                    begin
                        if(t.PStrb[0])
                            msip = t.PWData[0];
                    end
                    16'h4000: mtimecmp[31:0] = merge(mtimecmp[31:0], t.PWData, t.PStrb);
                    16'h4004:
                    begin
                        if (t.PSplit)
                            mtimecmp[31:0] = merge(mtimecmp[31:0], staged, strobes);
                        mtimecmp[63:32] = merge(mtimecmp[63:32], t.PWData, t.PStrb);
                    end
                    16'hBFF8:
                    begin
                        mtime[31:0] = merge(mtime[31:0], t.PWData, t.PStrb);
                        mtime_written = 1;
                    end
                    16'hBFFC:
                    begin
                        if (t.PSplit)
                            mtime[31:0] = merge(mtime[31:0], staged, strobes);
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
