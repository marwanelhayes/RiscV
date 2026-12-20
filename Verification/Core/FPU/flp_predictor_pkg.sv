// Used by flp_env_pkg.
package flp_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import flp_item_pkg::*;
    import flp_ref_pkg::*;

    // Used by flp_env_pkg.
    class flp_predictor extends base_predictor #(flp_item);

        `uvm_component_utils(flp_predictor)

        // Constructs the flp_predictor component with its name and parent.
        function new (string name = "flp_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        flp_item exp, exp_clone;

        logic [FLEN-1:0]      q_Result;
        logic [FINAL_DATA_WIDTH-1:0]     q_IntResult;
        fflags_t                         q_Fflags;

        // Creates the expected item and resets the shadow state.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = flp_item::type_id::create("exp");
            reset_shadow();
        endfunction:build_phase

        // Resets the shadow state on reset.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            reset_shadow();
        endtask:reset_phase

        // Clears the shadow result, integer result and flags registers.
        function void reset_shadow();
            q_Result    = '0;
            q_IntResult = '0;
            q_Fflags    = '0;
        endfunction:reset_shadow

        // Computes the expected result, integer result and flags for the operation using the shared reference model.
        function automatic void compute(
            input  flp_item t,
            output logic [FLEN-1:0]                 n_Result,
            output logic [FINAL_DATA_WIDTH-1:0]     n_IntResult,
            output fflags_t                         n_Fflags
        );
            logic [63:0] a, b, c, res, ires;
            fflags_t     ff;
            round_mode_t rm;
            flp_t        sf;
            rm = t.round_mode;
            if(rm == DYN)
                rm = RNE;
            sf  = src_fmt(t.operation, t.Fmt);
            a   = t.InA;
            b   = t.InB;
            c   = t.InC;
            if(sf == SINGLE)
            begin
                if(t.operation == FMV_X_S)
                    a = 64'(t.InA[31:0]);
                else
                    a = 64'(nan_unbox(t.InA));
            end
            if(t.Fmt == SINGLE)
            begin
                b = 64'(nan_unbox(t.InB));
                c = 64'(nan_unbox(t.InC));
            end
            res  = '0;
            ires = '0;
            // Dispatches the operation to its reference implementation.
            case(t.operation)
                FCVT_S_D:
                begin
                    res = fcvt_s_d(a, rm, ff);
                end
                FCVT_D_S:
                begin
                    res = fcvt_d_s(a, rm, ff);
                end
                default:
                begin
                    flp_ref_compute_fmt(t.Fmt, t.operation, rm, a, b, c, 64'(t.IntA), ff, res, ires);
                end
            endcase
            if(t.Fmt == SINGLE && !is_int_op(t.operation))
                res = nan_box(res[31:0]);
            n_Result    = res;
            n_IntResult = ires[FINAL_DATA_WIDTH-1:0];
            n_Fflags    = ff;
        endfunction:compute

        // Emits the expected item for t and then updates the reference model.
        virtual function void write (flp_item t);
            logic [FLEN-1:0]      n_Result;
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
