// =============================================================================
// flp_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the FPU.
//
// Implements the emit-before-update sequential reference pattern so its output
// transaction is published in lockstep with the registered DUT outputs the
// monitor sampled this cycle. The transaction received from the monitor is
// already aligned to the FPU's done pulse (intf2mon waits for done), so for
// each incoming item the predictor:
//   1. Emits the previously-computed shadow values that match the current
//      registered DUT outputs.
//   2. Recomputes the reference and updates the shadow for the next cycle.
//
// Result, IntResult and Fflags all come from flp_ref_pkg::flp_ref_compute
// (exact wide-integer model written from Unpriv F), the same model the ISS
// uses. Result is the FPR result and IntResult the GPR result (truncated to
// XLEN); the item compares only the one the operation writes.
// =============================================================================
package flp_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import flp_item_pkg::*;
    import flp_ref_pkg::*;

    // =========================================================================
    // flp_predictor: expected Result / IntResult / Fflags of every completed operation
    // =========================================================================
    class flp_predictor extends base_predictor #(flp_item);

        `uvm_component_utils(flp_predictor)

        function new (string name = "flp_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        flp_item exp, exp_clone;

        // ── Shadow registers (emit-before-update) ────────────────────────────
        logic [FINAL_FLP_WIDTH-1:0]      q_Result;
        logic [FINAL_DATA_WIDTH-1:0]     q_IntResult;
        fflags_t                         q_Fflags;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = flp_item::type_id::create("exp");
            reset_shadow();
        endfunction:build_phase

        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            reset_shadow();
        endtask:reset_phase

        function void reset_shadow();
            q_Result    = '0;
            q_IntResult = '0;
            q_Fflags    = '0;
        endfunction:reset_shadow

        // ── Reference (shared with the full-core ISS) ────────────────────────
        function automatic void compute(
            input  flp_item t,
            output logic [FINAL_FLP_WIDTH-1:0]      n_Result,
            output logic [FINAL_DATA_WIDTH-1:0]     n_IntResult,
            output fflags_t                         n_Fflags
        );
            logic [63:0] ires;
            round_mode_t rm;
            rm = t.round_mode;   // DYN is resolved to RNE by the model (frm is not an input of the unit)
            flp_ref_compute(t.operation, rm, t.InA, t.InB, t.InC, 64'(t.IntA),
                            n_Fflags, n_Result, ires);
            n_IntResult = ires[FINAL_DATA_WIDTH-1:0];
        endfunction:compute

        // ── Emit-before-update reference model ───────────────────────────────
        virtual function void write (flp_item t);
            logic [FINAL_FLP_WIDTH-1:0]      n_Result;
            logic [FINAL_DATA_WIDTH-1:0]     n_IntResult;
            fflags_t                         n_Fflags;

            if(!t.rst)
            begin
                exp.Result    = '0;
                exp.IntResult = '0;
                exp.Fflags    = '0;
                exp.copy_inputs(t);
            end
            else if(!t.valid)
            begin
                exp.Result    = q_Result;
                exp.IntResult = q_IntResult;
                exp.Fflags    = q_Fflags;
            end
            else
            begin
                compute(t, n_Result, n_IntResult, n_Fflags);
                exp.Result    = n_Result;
                exp.IntResult = n_IntResult;
                exp.Fflags    = n_Fflags;
                exp.copy_inputs(t);
            end
            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), {"CLONE FAILED: ", "Failed to clone expected item in predictor!"})
            else
                exp_port.write(exp_clone);

            if(!t.rst)
            begin
                reset_shadow();
            end
            else if(t.valid && t.done)
            begin
                q_Result    = exp.Result;
                q_IntResult = exp.IntResult;
                q_Fflags    = exp.Fflags;
            end
        endfunction:write

    endclass:flp_predictor

endpackage: flp_predictor_pkg
