// =============================================================================
// clint_item_pkg.sv
// -----------------------------------------------------------------------------
// CLINT sequence item: one clock cycle of the APB4 port, plus the DUT outputs.
//
// The driver turns a randomized item into one APB transfer (setup cycle, access
// cycle, Gap idle cycles); the monitor publishes one item per clock, so the
// predictor and the scoreboard follow the DUT cycle by cycle. The kind picks
// the register the transfer targets (ACLINT layout, card B7 W3a).
// =============================================================================
package clint_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    typedef enum {K_MSIP_W, K_MSIP_R, K_CMP_LO_W, K_CMP_LO_R, K_CMP_HI_W, K_CMP_HI_R,
                  K_TIME_LO_W, K_TIME_LO_R, K_TIME_HI_W, K_TIME_HI_R, K_UNMAPPED} clint_kind_t;

    class clint_item extends uvm_sequence_item;

        `uvm_object_utils(clint_item)

        function new (string name = "clint_item");
            super.new(name);
        endfunction:new

        // ─── Stimulus ───────────────────────────────────────────────────────
        rand clint_kind_t   kind;
        rand logic          rst;
        rand logic          PWrite;
        rand logic [15:0]   PAddr;
        rand logic [31:0]   PWData;
        rand logic [3:0]    PStrb;
        rand int unsigned   Gap = 1;            // idle cycles after the access (RAL items keep 1)

        // ─── Sampled by the monitor (the driver owns PSel/PEnable) ───────────
        logic               PSel, PEnable;
        logic [31:0]        PRData;
        logic               PReady, PSlvErr;
        logic               MTimerIrq, MSoftIrq;
        logic [63:0]        MTime;

        bit chk_rdata = 0;                      // PRData is defined: an access phase of a read

        // Low reset probability: reset in the middle of a run, not all the time
        constraint LowResetProb { rst dist {0:=1, 1:=500}; }

        constraint KindProb
        {
            kind dist {K_MSIP_W:=6, K_MSIP_R:=4, K_CMP_LO_W:=8, K_CMP_LO_R:=4, K_CMP_HI_W:=8, K_CMP_HI_R:=4,
                       K_TIME_LO_W:=6, K_TIME_LO_R:=6, K_TIME_HI_W:=4, K_TIME_HI_R:=6, K_UNMAPPED:=10};
        }

        // The kind fixes the word and the direction; word-aligned, as the bridge issues
        constraint Aligned { PAddr[1:0] == 2'b00; }
        constraint Target
        {
            kind inside {K_MSIP_W,   K_MSIP_R}   -> PAddr == 16'h0000;
            kind inside {K_CMP_LO_W, K_CMP_LO_R} -> PAddr == 16'h4000;
            kind inside {K_CMP_HI_W, K_CMP_HI_R} -> PAddr == 16'h4004;
            kind inside {K_TIME_LO_W, K_TIME_LO_R} -> PAddr == 16'hBFF8;
            kind inside {K_TIME_HI_W, K_TIME_HI_R} -> PAddr == 16'hBFFC;
            !(PAddr inside {16'h0000, 16'h4000, 16'h4004, 16'hBFF8, 16'hBFFC}) <-> kind == K_UNMAPPED;
        }
        constraint Unmapped
        {
            kind == K_UNMAPPED -> PAddr dist {16'h0004:=2, 16'h3FFC:=2, 16'h4008:=2, 16'hBFF4:=2, 16'hC000:=2, 16'hFFFC:=2,
                                              [16'h0008:16'hFFF8]:/6};
        }
        constraint Direction
        {
            kind inside {K_MSIP_W, K_CMP_LO_W, K_CMP_HI_W, K_TIME_LO_W, K_TIME_HI_W} -> PWrite == 1'b1;
            kind inside {K_MSIP_R, K_CMP_LO_R, K_CMP_HI_R, K_TIME_LO_R, K_TIME_HI_R} -> PWrite == 1'b0;
        }
        // APB4: PSTRB is low on reads
        constraint Strobes
        {
            PWrite  -> PStrb dist {4'hF:=6, [4'h0:4'hE]:/4};
            !PWrite -> PStrb == 4'h0;
        }
        constraint Data { PWData dist {32'h0000_0000:=2, 32'hFFFF_FFFF:=2, [32'h0:32'hFFFF_FFFF]:/6}; }
        constraint GapProb { Gap dist {0:=3, 1:=2, 2:=1, 3:=1}; }

        virtual function string convert2str();
            return $sformatf("Inputs: rst=%0d kind=%s PSel=%0d PEnable=%0d PWrite=%0d PAddr=%04h PWData=%08h PStrb=%04b Gap=%0d Outputs: PRData=%08h PReady=%0d PSlvErr=%0d MTimerIrq=%0d MSoftIrq=%0d MTime=%016h",
                             rst, kind.name(), PSel, PEnable, PWrite, PAddr, PWData, PStrb, Gap, PRData, PReady, PSlvErr, MTimerIrq, MSoftIrq, MTime);
        endfunction:convert2str

        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // this = actual, rhs = expected
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            clint_item e;
            bit ok;
            if(!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a clint_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            ok &= chk("MTime", MTime, e.MTime);
            ok &= chk("MTimerIrq", MTimerIrq, e.MTimerIrq) & chk("MSoftIrq", MSoftIrq, e.MSoftIrq);
            ok &= chk("PReady", PReady, e.PReady) & chk("PSlvErr", PSlvErr, e.PSlvErr);
            if(e.chk_rdata)
                ok &= chk("PRData", PRData, e.PRData);
            return ok;
        endfunction:do_compare

        virtual function void do_copy(uvm_object rhs);
            clint_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a clint_item")
                return;
            end
            kind = r.kind;
            rst = r.rst;
            PSel = r.PSel;
            PEnable = r.PEnable;
            PWrite = r.PWrite;
            PAddr = r.PAddr;
            PWData = r.PWData;
            PStrb = r.PStrb;
            Gap = r.Gap;
            PRData = r.PRData;
            PReady = r.PReady;
            PSlvErr = r.PSlvErr;
            MTimerIrq = r.MTimerIrq;
            MSoftIrq = r.MSoftIrq;
            MTime = r.MTime;
            chk_rdata = r.chk_rdata;
        endfunction:do_copy

        // The predictor builds the expected item from the inputs of the sampled one
        function void copy_inputs(clint_item r);
            kind = r.kind;
            rst = r.rst;
            PSel = r.PSel;
            PEnable = r.PEnable;
            PWrite = r.PWrite;
            PAddr = r.PAddr;
            PWData = r.PWData;
            PStrb = r.PStrb;
            Gap = r.Gap;
        endfunction:copy_inputs

    endclass:clint_item

endpackage:clint_item_pkg
