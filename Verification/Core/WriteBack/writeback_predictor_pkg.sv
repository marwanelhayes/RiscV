// Used by writeback_env_pkg.
package writeback_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import writeback_item_pkg::*;

    // Used by writeback_env_pkg.
    class writeback_predictor extends base_predictor #(writeback_item);

        `uvm_component_utils(writeback_predictor)

        // Constructs the writeback_predictor object and passes its name and parent to the base class.
        function new (string name = "writeback_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        writeback_item exp, exp_clone, shadow_inputs;

        logic [FINAL_DATA_WIDTH-1:0] q_PCF;
        logic [63:0] reset_vector = BENCH_RESET_VECTOR;

        // Creates the expected-item object and the output port.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = writeback_item::type_id::create("exp");
            reset_shadow();
        endfunction:build_phase

        // Sets the PC shadow to the reset vector at reset.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            reset_shadow();
        endtask:reset_phase

        // Sets the PC shadow to the reset vector.
        function void reset_shadow();
            q_PCF = FINAL_DATA_WIDTH'(reset_vector);
        endfunction:reset_shadow

        // Selects the write-back result from the selector, as wb_stage does.
        function automatic logic [FINAL_DATA_WIDTH-1:0] compute_result(writeback_item t);
            // Maps the result selector to its write-back source.
            case(t.SelectorW)
                ALUToReg: compute_result = t.ALUOutW;
                MemToReg: compute_result = t.ReadDataW;
                CSRToReg: compute_result = t.CsrOutW;
                PCToReg : compute_result = t.PCPlus4W;
                default : compute_result = '0;
            endcase
        endfunction:compute_result

        // Advances the PC shadow from this cycle's trap, branch, stall and sequential inputs.
        function void update_shadow(writeback_item t);
            if(t.TrapIsSet)
                q_PCF = t.CsrOutPC;
            else if(t.PCSrcE)
                q_PCF = t.PCBranchE;
            else if(!t.StallF)
                q_PCF = t.PCPlus4F;
        endfunction:update_shadow

        // Computes the expected result and PC for one item and emits it before the shadow is updated.
        virtual function void write (writeback_item t);
            if(!t.rst)
                reset_shadow();

            exp.ResultW = compute_result(t);

            exp.PCF = q_PCF;

            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            if(t.rst)
                update_shadow(t);
            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to copy inputs to shadow - check for non-cloneable fields")
        endfunction:write

    endclass:writeback_predictor

endpackage:writeback_predictor_pkg
