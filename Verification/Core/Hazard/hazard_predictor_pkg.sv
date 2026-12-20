// Used by hazard_env_pkg.
package hazard_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import hazard_item_pkg::*;

    // Used by hazard_env_pkg.
    class hazard_predictor extends base_predictor #(hazard_item);

        `uvm_component_utils(hazard_predictor)

        // Constructs the hazard_predictor object and passes its name and parent to the base class.
        function new (string name = "hazard_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        hazard_item exp_clone , exp;

        logic LWStall, FpLoadStall, ExWait, MemoryStall, FlushYounger;

        // Creates the expected-item object and the output port.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = hazard_item::type_id::create("exp");
        endfunction:build_phase

        // Computes the expected stall, flush and FPU-wait outputs for one item.
        virtual function void compute(hazard_item t);
            FpLoadStall = t.FpLoadE && t.FpReadsD && ((t.RdFE == t.Rs1FD) || (t.RdFE == t.Rs2FD) || (t.RdFE == t.Rs3FD));
            LWStall    = ((t.SelectorE == MemToReg) && (t.RdE != zero) && ((t.RdE == t.Rs1D) || (t.RdE == t.Rs2D))) || FpLoadStall;
            ExWait     = (t.FPUValidE && !t.FPUDoneE) || t.WfiStallE;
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

        // Returns the GPR forwarding select for rs, with MEM taking priority over WB.
        function logic [2:0] gpr_forward(hazard_item t, gpr_t rs);
            if (rs == zero)
                return 3'b000;
            if (t.RegWriteM && (t.RdM == rs))
                return 3'b010;
            if (t.RegWriteW && (t.RdW == rs))
                return 3'b001;
            return 3'b000;
        endfunction:gpr_forward

        // Returns the FPR forwarding select for rs, with MEM taking priority over WB.
        function logic [1:0] fpr_forward(hazard_item t, fpr_t rs);
            if (t.FPURegWriteM && (t.RdFM == rs))
                return 2'b10;
            if (t.FPURegWriteW && (t.RdFW == rs))
                return 2'b01;
            return 2'b00;
        endfunction:fpr_forward

        // Computes the expected outputs for one observed item and sends them to the scoreboard.
        virtual function void write (hazard_item t);

            exp.copy_inputs(t);
            compute(t);
            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields or type mismatches")
            else
                exp_port.write(exp_clone);
        endfunction:write

    endclass:hazard_predictor

endpackage:hazard_predictor_pkg
