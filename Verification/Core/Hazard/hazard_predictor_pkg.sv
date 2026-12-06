// =============================================================================
// hazard_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the Hazard Unit.
//
// hazard_unit.sv is 100% combinational - every output (forward selects,
// StallF/D/E/M/W, FlushD/E/M/W) is
// driven by an always_comb block that is purely a function of the current
// monitored inputs. There is no clock, no reset, and no pipeline register
// inside the module, so there is no need for the emit-before-update shadow
// pattern used in the pipelined-stage predictors (decode, execute, fpu, csr).
//
// Flow:
//   1. Listen on the monitor analysis port (subscriber pattern).
//   2. Recompute every output from t.* combinationally in the SAME cycle.
//   3. Publish the expected transaction on exp_port.
//
// The scoreboard's in-order FIFOs absorb the monitor/predictor arrival skew
// the same way they do for the other stages, so the comparator pattern
// stays consistent across the project.
// =============================================================================
package hazard_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import hazard_item_pkg::*;

    class hazard_predictor extends base_predictor #(hazard_item);

        `uvm_component_utils(hazard_predictor)

        function new (string name = "hazard_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        hazard_item exp_clone , exp;

        logic LWStall, FpLoadStall, ExWait, MemoryStall, FlushYounger;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = hazard_item::type_id::create("exp");
        endfunction:build_phase

        // ── Spec model, not a copy of the RTL ──────
        //   - x0 is never a real dependency (reads 0, writes are dropped).
        //   - f0 is a real register and is forwarded like any other FPR.
        //   - Forwarding takes the youngest producer: MEM before WB.
        //   - A cache miss or FENCE.I maintenance freezes every stage (F..W).
        //   - An FP instruction holds F/D/E until the FPU is done; M gets a bubble.
        //   - A load-use hazard holds F/D; E gets a bubble (only if E advances).
        //   - FLW is a load too, so its rd is compared with the integer sources
        //     (a spurious one-cycle bubble, accepted); in addition an FP consumer
        //     (FpReadsD) of the FLW destination holds F/D one cycle, then forwards
        //     from W (Unpriv F: FLW writes f[rd], f0 included).
        //   - M redirects squash younger instructions. Trap entry also squashes M.
        //   - FENCE.I issue and restart flush D and E.
        //   - WFI wait (WfiStallE) holds F/D/E like an FP wait; M gets a bubble.
        //   - A page-table walk (PTWBusy) freezes every stage like a cache miss.
        //   - An I-walk waiting for the port (ITLBWaitF) holds F/D like a load-use hazard.
        virtual function void compute(hazard_item t);
            FpLoadStall = t.FpLoadE && t.FpReadsD && ((t.RdFE == t.Rs1FD) || (t.RdFE == t.Rs2FD) || (t.RdFE == t.Rs3FD));
            LWStall    = ((t.SelectorE == MemToReg) && (t.RdE != zero) && ((t.RdE == t.Rs1D) || (t.RdE == t.Rs2D))) || FpLoadStall;
            ExWait     = (t.FPUValidE && !t.FPUDoneE) || t.WfiStallE;   // EX held, M bubbled
            MemoryStall  = !t.ICacheHit || !t.DCacheHit || t.FenceIBusyM || t.PTWBusy;
            FlushYounger = t.PCSrcE || t.TrapIsSet || t.SerializeM || t.FenceIFlush;

            exp.ForwardAE = gpr_forward(t, t.Rs1E);
            exp.ForwardBE = gpr_forward(t, t.Rs2E);
            exp.ForwardFloatingAE = fpr_forward(t, t.Rs1FE);
            exp.ForwardFloatingBE = fpr_forward(t, t.Rs2FE);
            exp.ForwardFloatingCE = fpr_forward(t, t.Rs3FE);

            exp.StallF = MemoryStall || ExWait || LWStall || t.ITLBWaitF;
            exp.StallD = MemoryStall || ExWait || LWStall || t.ITLBWaitF;
            exp.StallE = MemoryStall || ExWait;
            exp.StallM = MemoryStall;
            exp.StallW = MemoryStall;
            exp.FlushD = FlushYounger;
            exp.FlushE = FlushYounger || ((LWStall || t.ITLBWaitF) && !exp.StallE);
            exp.FlushM = t.TrapIsSet || t.SerializeM || (ExWait && !MemoryStall);
            exp.FlushW = t.TrapTakenM;
        endfunction:compute

        // 000 = register file, 010 = MEM result, 001 = WB result.
        function logic [2:0] gpr_forward(hazard_item t, gpr_t rs);
            if (rs == zero)
                return 3'b000;
            if (t.RegWriteM && (t.RdM == rs))
                return 3'b010;
            if (t.RegWriteW && (t.RdW == rs))
                return 3'b001;
            return 3'b000;
        endfunction:gpr_forward

        // 00 = register file, 10 = MEM result, 01 = WB result.
        function logic [1:0] fpr_forward(hazard_item t, fpr_t rs);
            if (t.FPURegWriteM && (t.RdFM == rs))
                return 2'b10;
            if (t.FPURegWriteW && (t.RdFW == rs))
                return 2'b01;
            return 2'b00;
        endfunction:fpr_forward

        // ── Combinational reference model ────────────────────────────────────
        // Written from the pipeline-control contract. No shadow,
        // no reset hook - every output is a pure function of current inputs.
        virtual function void write (hazard_item t);

            // Copy stimulus side of the transaction so the scoreboard can
            // print the same input context as the monitored item.
            exp.copy_inputs(t);
            compute(t);
            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields or type mismatches")
            else
                exp_port.write(exp_clone);
        endfunction:write

    endclass:hazard_predictor

endpackage:hazard_predictor_pkg
