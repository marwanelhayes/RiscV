// =============================================================================
// plic_predictor_pkg.sv
// -----------------------------------------------------------------------------
// PLIC reference model, written from the RISC-V PLIC specification (sections
// cited below), never from the RTL. It steps once
// per sampled bus cycle and emits the expected outputs of that cycle:
//   - EIP[c] = some source pending, enabled for c and priority > threshold[c]
//   - claim read: highest priority pending source enabled for c with priority
//     > 0, lowest ID on a tie; threshold not applied (PLIC spec 6, 8, 9)
//   - claim read in the access phase clears pending and sets in flight
//   - complete write: clears in flight only if the ID is enabled for that
//     context, else silently ignored (PLIC spec 7)
//   - gateway: pending is set while the line is high and the source is not in
//     flight (PLIC spec 5, level sensitive)
//   - registers: priority (WARL, PRIO_W bits), pending (read-only), enable
//     (bit 0 reserved), threshold, with APB4 byte strobes; any other offset
//     reads 0 and ignores writes
// Decoupling from the DUT: the model holds its own state and is advanced by
// the monitored inputs only (rst low resets it).
//
// Coverage of the model's decisions (outcomes the stimulus alone cannot show):
// model_cg (claim / complete outcome x context), gw_cg (gateway events),
// eip_cg (which outputs are high). See Verification/COVERAGE_README.md.
// =============================================================================
package plic_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import plic_item_pkg::*;

    typedef enum
    {
        EV_CLAIM_NONE,           // nothing claimable
        EV_CLAIM_ID,             // a source returned
        EV_CLAIM_TIE,            // returned source won a priority tie by lowest ID
        EV_CLAIM_BELOW_THR,      // returned source, but EIP is low (priority <= threshold)
        EV_CLAIM_PRIO0,          // 0 returned although a pending enabled source has priority 0
        EV_CLAIM_DISABLED,       // 0 returned although a source is pending but not enabled here
        EV_COMPLETE_RELEASED,    // enabled ID in flight: released
        EV_COMPLETE_NOT_FLIGHT,  // enabled ID not in flight: no change
        EV_COMPLETE_NOT_ENABLED, // ID 1..N not enabled for the context: ignored
        EV_COMPLETE_ZERO         // ID 0: ignored
    } model_ev_t;

    typedef enum { GW_BLOCKED, GW_SET, GW_REPEND } gw_ev_t;

    // =========================================================================
    // plic_predictor: PLIC state model and expected outputs
    // =========================================================================
    class plic_predictor extends base_predictor #(plic_item);

        `uvm_component_utils(plic_predictor)

        // ─── Model state ─────────────────────────────────────────────────────
        bit [PLIC_SOURCES:1]  pending;
        bit [PLIC_SOURCES:1]  inflight;
        bit [PLIC_SOURCES:1]  completed; // completed since the last claim (coverage only)
        bit [PLIC_SOURCES:1]  en        [2];
        bit [PLIC_PRIO_W-1:0] thr       [2];
        bit [PLIC_PRIO_W-1:0] prio      [1:PLIC_SOURCES];

        // ─── Coverage of the model's decisions ───────────────────────────────
        model_ev_t cov_ev;
        bit        cov_ctx;
        gw_ev_t    cov_gw;
        bit [1:0]  cov_eip;

        // Why: each outcome of the spec rules, per context; every cross bin is reachable for both contexts
        covergroup model_cg;
            Ev_cg:  coverpoint cov_ev
            {
                bins claim_none        = {EV_CLAIM_NONE};
                bins claim_id          = {EV_CLAIM_ID};
                bins claim_tie         = {EV_CLAIM_TIE};
                bins claim_below_thr   = {EV_CLAIM_BELOW_THR};
                bins claim_prio0       = {EV_CLAIM_PRIO0};
                bins claim_disabled    = {EV_CLAIM_DISABLED};
                bins complete_released = {EV_COMPLETE_RELEASED};
                bins complete_no_flight= {EV_COMPLETE_NOT_FLIGHT};
                bins complete_not_en   = {EV_COMPLETE_NOT_ENABLED};
                bins complete_zero     = {EV_COMPLETE_ZERO};
            }
            Ctx_cg: coverpoint cov_ctx { bins m = {0}; bins s = {1}; }
            EvCtx_cx: cross Ev_cg, Ctx_cg;
        endgroup:model_cg

        // Why: the three gateway behaviours (set, held back by in flight, re-pend after complete)
        covergroup gw_cg;
            Gw_cg: coverpoint cov_gw { bins blocked = {GW_BLOCKED}; bins set = {GW_SET}; bins repend = {GW_REPEND}; }
        endgroup:gw_cg

        // Why: routing to the two outputs, M only, S only, both, none
        covergroup eip_cg;
            Eip_cg: coverpoint cov_eip { bins none = {2'b00}; bins m_only = {2'b01}; bins s_only = {2'b10}; bins both = {2'b11}; }
        endgroup:eip_cg

        function new (string name = "plic_predictor", uvm_component parent = null);
            super.new(name, parent);
            model_cg = new();
            gw_cg = new();
            eip_cg = new();
            reset_model();
        endfunction:new

        function void reset_model ();
            pending = '0;
            inflight = '0;
            completed = '0;
            en = '{'0, '0};
            thr = '{'0, '0};
            for (int i = 1; i <= PLIC_SOURCES; i++)
                prio[i] = '0;
        endfunction:reset_model

        // ─── Spec rules ──────────────────────────────────────────────────────
        // Claimable: pending, enabled for c, priority > 0. Winner: highest priority, then lowest ID
        function int claim_id (bit c, output bit tie);
            int best   = 0;
            int winner = 0;
            int n_best = 0;
            for (int i = 1; i <= PLIC_SOURCES; i++)
                if (pending[i] && en[c][i] && int'(prio[i]) > best)
                    best = int'(prio[i]);
            tie = 0;
            if (best == 0)
                return 0;
            for (int i = 1; i <= PLIC_SOURCES; i++)
                if (pending[i] && en[c][i] && int'(prio[i]) == best)
                begin
                    n_best++;
                    if (winner == 0)
                        winner = i;
                end
            tie = (n_best > 1);
            return winner;
        endfunction:claim_id

        function bit eip (bit c);
            for (int i = 1; i <= PLIC_SOURCES; i++)
                if (pending[i] && en[c][i] && prio[i] > thr[c])
                    return 1'b1;
            return 1'b0;
        endfunction:eip

        function bit [31:0] merge (bit [31:0] old_v, bit [31:0] new_v, bit [3:0] strb);
            for (int b = 0; b < 4; b++)
                if (strb[b])
                    old_v[8*b +: 8] = new_v[8*b +: 8];
            return old_v;
        endfunction:merge

        // Register read value; offset decode from the register map of the PLIC spec
        function bit [31:0] read_reg (bit [PLIC_OFF_W-1:0] a);
            bit [PLIC_OFF_W-1:0] w   = {a[PLIC_OFF_W-1:2], 2'b00};
            bit                  tie;
            if (w >= 26'h4 && w <= 26'h4 * PLIC_SOURCES)
                return 32'(prio[w >> 2]);
            if (w == 26'h001000)
                return 32'({pending, 1'b0});
            for (int c = 0; c < 2; c++)
            begin
                if (w == 26'h002000 + 26'h80 * c)
                    return 32'({en[c], 1'b0});
                if (w == 26'h200000 + 26'h1000 * c)
                    return 32'(thr[c]);
                if (w == 26'h200004 + 26'h1000 * c)
                    return 32'(claim_id(c, tie));
            end
            return 32'd0;
        endfunction:read_reg

        // Sample the model's decision for the coverage groups
        function void sample_claim (bit c, int id, bit tie);
            cov_ctx = c;
            cov_ev = (id == 0) ? EV_CLAIM_NONE : EV_CLAIM_ID;
            model_cg.sample();
            if (tie)
            begin
                cov_ev = EV_CLAIM_TIE;
                model_cg.sample();
            end
            if (id != 0 && !eip(c))
            begin
                cov_ev = EV_CLAIM_BELOW_THR;
                model_cg.sample();
            end
            if (id == 0)
                for (int i = 1; i <= PLIC_SOURCES; i++)
                begin
                    if (pending[i] && en[c][i] && prio[i] == 0)
                    begin
                        cov_ev = EV_CLAIM_PRIO0;
                        model_cg.sample();
                        break;
                    end
                end
            if (id == 0)
                for (int i = 1; i <= PLIC_SOURCES; i++)
                begin
                    if (pending[i] && !en[c][i])
                    begin
                        cov_ev = EV_CLAIM_DISABLED;
                        model_cg.sample();
                        break;
                    end
                end
        endfunction:sample_claim

        virtual function void write (T t);
            plic_item e;
            bit [PLIC_SOURCES:1] pend_n;
            bit [PLIC_SOURCES:1] infl_n;
            bit [31:0]           data;
            bit [PLIC_OFF_W-1:0] w;
            bit                  tie;
            int                  id;
            if (!$cast(e, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone PLIC transaction")
            e.PReady = 1'b1;
            e.PSlvErr = 1'b0;
            if (!t.rst)
            begin
                reset_model();
                e.MExtIrq = 1'b0;
                e.SExtIrq = 1'b0;
                e.PRData = '0;
            end
            else
            begin
                e.MExtIrq = eip(0);
                e.SExtIrq = eip(1);
                e.PRData = read_reg(t.PAddr);
                cov_eip = {e.SExtIrq, e.MExtIrq};
                eip_cg.sample();

                // Gateway: set while the line is high and the source is not in flight
                pend_n = pending | (t.IrqSources & ~inflight);
                infl_n = inflight;
                for (int i = 1; i <= PLIC_SOURCES; i++)
                begin
                    if (t.IrqSources[i] && inflight[i])
                    begin
                        cov_gw = GW_BLOCKED;
                        gw_cg.sample();
                    end
                    if (pend_n[i] && !pending[i])
                    begin
                        cov_gw = completed[i] ? GW_REPEND : GW_SET;
                        gw_cg.sample();
                    end
                end

                // APB access phase only: side effects of claim and complete, register writes
                if (t.PSel && t.PEnable)
                begin
                    w = {t.PAddr[PLIC_OFF_W-1:2], 2'b00};
                    for (int c = 0; c < 2; c++)
                    begin
                        if (w == 26'h200004 + 26'h1000 * c)
                        begin
                            if (!t.PWrite)
                            begin
                                id = claim_id(c, tie);
                                sample_claim(c, id, tie);
                                if (id != 0)
                                begin
                                    pend_n[id] = 1'b0;
                                    infl_n[id] = 1'b1;
                                    completed[id] = 1'b0;
                                end
                            end
                            else
                            begin
                                data = merge(32'd0, t.PWData, t.PStrb);
                                cov_ctx = c;
                                if (data == 0)
                                    cov_ev = EV_COMPLETE_ZERO;
                                else if (data > PLIC_SOURCES || !en[c][data[4:0]])
                                    cov_ev = EV_COMPLETE_NOT_ENABLED;
                                else if (!inflight[data[4:0]])
                                    cov_ev = EV_COMPLETE_NOT_FLIGHT;
                                else
                                    cov_ev = EV_COMPLETE_RELEASED;
                                model_cg.sample();
                                if (cov_ev == EV_COMPLETE_RELEASED)
                                begin
                                    infl_n[data[4:0]] = 1'b0;
                                    completed[data[4:0]] = 1'b1;
                                end
                            end
                        end
                        if (t.PWrite && w == 26'h002000 + 26'h80 * c)
                            en[c] = merge(32'({en[c], 1'b0}), t.PWData, t.PStrb) >> 1;
                        if (t.PWrite && w == 26'h200000 + 26'h1000 * c)
                            thr[c] = merge(32'(thr[c]), t.PWData, t.PStrb);
                    end
                    if (t.PWrite && w >= 26'h4 && w <= 26'h4 * PLIC_SOURCES)
                        prio[w >> 2] = merge(32'(prio[w >> 2]), t.PWData, t.PStrb);
                end
                pending = pend_n;
                inflight = infl_n;
            end
            exp_port.write(e);
        endfunction:write

    endclass:plic_predictor

endpackage:plic_predictor_pkg
