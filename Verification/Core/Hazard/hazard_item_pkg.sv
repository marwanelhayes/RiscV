// =============================================================================
// hazard_item_pkg.sv
// -----------------------------------------------------------------------------
// Hazard unit sequence item package for UVM verification.
// =============================================================================
package hazard_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    class hazard_item extends uvm_sequence_item;
        
        `uvm_object_utils(hazard_item)

        function new (string name = "hazard_item");
            super.new(name);
        endfunction: new

        rand gpr_t Rs1E;
        rand gpr_t Rs2E;
        rand gpr_t RdE;
        rand gpr_t Rs1D; 
        rand gpr_t Rs2D; 
        rand gpr_t RdM;
        rand gpr_t RdW;
        rand logic RegWriteM;
        rand logic RegWriteW;
        rand selector_t SelectorE;
        rand logic PCSrcE; 
        rand logic TrapIsSet;
        rand logic TrapTakenM;
        rand logic SerializeM;
        rand fpr_t RdFM;
        rand fpr_t RdFW;
        rand fpr_t Rs1FE;
        rand fpr_t Rs2FE;
        rand fpr_t Rs3FE;
        rand fpr_t RdFE;
        rand fpr_t Rs1FD;
        rand fpr_t Rs2FD;
        rand fpr_t Rs3FD;
        rand logic FpLoadE;
        rand logic FpReadsD;
        rand logic FPURegWriteM;
        rand logic FPURegWriteW;
        rand logic FPUValidE;
        rand logic FPUDoneE;
        rand logic ICacheHit;
        rand logic DCacheHit;
        rand logic FenceIBusyM;
        rand logic FenceIFlush;
        rand logic WfiStallE;
        rand logic PTWBusy;
        rand logic ITLBWaitF;
        

        logic [2:0] ForwardAE;
        logic [2:0] ForwardBE;
        logic StallD;
        logic StallF;
        logic FlushE;
        logic FlushD;
        logic StallE;
        logic StallM;
        logic StallW;
        logic FlushM;
        logic FlushW;
        logic [1:0] ForwardFloatingAE;
        logic [1:0] ForwardFloatingBE;
        logic [1:0] ForwardFloatingCE;


        // EX and M redirects each require their own stage to advance.
        constraint RedirectOnlyWhenEAdvances
        {
            (PCSrcE || FenceIFlush) ->
                (ICacheHit && DCacheHit && !FenceIBusyM && !PTWBusy && !(FPUValidE && !FPUDoneE) && !WfiStallE);
        }
        constraint RedirectAtM
        {
            (TrapIsSet || SerializeM) -> (ICacheHit && DCacheHit && !FenceIBusyM && !PTWBusy);
            TrapTakenM -> TrapIsSet;
            SerializeM -> !TrapIsSet;
        }
        constraint WfiStallProb { WfiStallE dist {0:=85, 1:=15}; }
        constraint FpLoadProb   { FpLoadE dist {0:=70, 1:=30}; FpReadsD dist {0:=30, 1:=70}; }
        constraint PtwProb      { PTWBusy dist {0:=90, 1:=10}; ITLBWaitF dist {0:=85, 1:=15}; }

        virtual function string convert2str();
            return $sformatf("Inputs: Rs1E = %s | Rs2E = %s | RdE = %s | Rs1D = %s | Rs2D = %s | RdM = %s | RdW = %s | RegWriteM = %0d | RegWriteW = %0d | SelectorE = %s | PCSrcE = %0d | TrapIsSet = %0d | TrapTakenM = %0d | SerializeM = %0d | RdFM = %s | RdFW = %s | Rs1FE = %s | Rs2FE = %s | Rs3FE = %s | RdFE = %s | Rs1FD = %s | Rs2FD = %s | Rs3FD = %s | FpLoadE = %0b | FpReadsD = %0b | FPURegWriteM = %0d | FPURegWriteW = %0d | FPUValidE = %0d | FPUDoneE = %0d | ICacheHit = %0b | DCacheHit = %0b | FenceIBusyM = %0b | FenceIFlush = %0b | WfiStallE = %0b | PTWBusy = %0b | ITLBWaitF = %0b
            Outputs: ForwardAE = %0b | ForwardBE = %0b | StallD = %0d | StallF = %0d | StallE = %0d | StallM = %0d | StallW = %0d | FlushE = %0d | FlushD = %0d | FlushM = %0d | FlushW = %0d | ForwardFloatingAE = %0b | ForwardFloatingBE = %0b | ForwardFloatingCE = %0b",
            Rs1E.name(),Rs2E.name(),RdE.name(),Rs1D.name(),Rs2D.name(),RdM.name(),RdW.name(),RegWriteM,RegWriteW,SelectorE.name(),PCSrcE,TrapIsSet,TrapTakenM,SerializeM,RdFM.name(),RdFW.name(),Rs1FE.name(),Rs2FE.name(),Rs3FE.name(),RdFE.name(),Rs1FD.name(),Rs2FD.name(),Rs3FD.name(),FpLoadE,FpReadsD,FPURegWriteM,FPURegWriteW,FPUValidE,FPUDoneE,
            ICacheHit,DCacheHit,FenceIBusyM,FenceIFlush,WfiStallE,PTWBusy,ITLBWaitF,
            ForwardAE,ForwardBE,StallD,StallF,StallE,StallM,StallW,FlushE,FlushD,FlushM,FlushW,ForwardFloatingAE,ForwardFloatingBE,ForwardFloatingCE);
        endfunction: convert2str

        // ── UVM do_compare ───────────────────────────────────────────────
        // Field-by-field equality on the combinational outputs. Used
        // by the scoreboard's in-order comparator via uvm_object::compare.
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            hazard_item other;
            bit ok;
            bit super_ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a hazard_item")
                return 1'b0;
            end

            super_ok  = super.do_compare(rhs, comparer);
            ok = super_ok
                && (this.ForwardAE         === other.ForwardAE)
                && (this.ForwardBE         === other.ForwardBE)
                && (this.ForwardFloatingAE === other.ForwardFloatingAE)
                && (this.ForwardFloatingBE === other.ForwardFloatingBE)
                && (this.ForwardFloatingCE === other.ForwardFloatingCE)
                && (this.StallD            === other.StallD)
                && (this.StallF            === other.StallF)
                && (this.StallE            === other.StallE)
                && (this.StallM            === other.StallM)
                && (this.StallW            === other.StallW)
                && (this.FlushE            === other.FlushE)
                && (this.FlushD            === other.FlushD)
                && (this.FlushM            === other.FlushM)
                && (this.FlushW            === other.FlushW);
            if(this.ForwardAE !== other.ForwardAE)
                `uvm_info(get_type_name(), {"ForwardAE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.ForwardAE, this.ForwardAE)}, UVM_LOW)
            if(this.ForwardBE !== other.ForwardBE)
                `uvm_info(get_type_name(), {"ForwardBE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.ForwardBE, this.ForwardBE)}, UVM_LOW)
            if(this.ForwardFloatingAE !== other.ForwardFloatingAE)
                `uvm_info(get_type_name(), {"ForwardFloatingAE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.ForwardFloatingAE, this.ForwardFloatingAE)}, UVM_LOW)
            if(this.ForwardFloatingBE !== other.ForwardFloatingBE)
                `uvm_info(get_type_name(), {"ForwardFloatingBE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.ForwardFloatingBE, this.ForwardFloatingBE)}, UVM_LOW)
            if(this.ForwardFloatingCE !== other.ForwardFloatingCE)
                `uvm_info(get_type_name(), {"ForwardFloatingCE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.ForwardFloatingCE, this.ForwardFloatingCE)}, UVM_LOW)
            if(this.StallD !== other.StallD)
                `uvm_info(get_type_name(), {"StallD mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.StallD, this.StallD)}, UVM_LOW)
            if(this.StallF !== other.StallF)
                `uvm_info(get_type_name(), {"StallF mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.StallF, this.StallF)}, UVM_LOW)
            if(this.FlushE !== other.FlushE)
                `uvm_info(get_type_name(), {"FlushE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.FlushE, this.FlushE)}, UVM_LOW)
            if(this.FlushD !== other.FlushD)
                `uvm_info(get_type_name(), {"FlushD mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.FlushD, this.FlushD)}, UVM_LOW)
            if(this.StallE !== other.StallE)
                `uvm_info(get_type_name(), {"StallE mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.StallE, this.StallE)}, UVM_LOW)
            if(this.StallM !== other.StallM)
                `uvm_info(get_type_name(), {"StallM mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.StallM, this.StallM)}, UVM_LOW)
            if(this.StallW !== other.StallW)
                `uvm_info(get_type_name(), {"StallW mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.StallW, this.StallW)}, UVM_LOW)
            if(this.FlushM !== other.FlushM)
                `uvm_info(get_type_name(), {"FlushM mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.FlushM, this.FlushM)}, UVM_LOW)
            if(this.FlushW !== other.FlushW)
                `uvm_info(get_type_name(), {"FlushW mismatch: ", $sformatf("Expected: %0h, Actual: %0h", other.FlushW, this.FlushW)}, UVM_LOW)
            return ok;
        endfunction:do_compare

        // ── UVM do_copy ──────────────────────────────────────────────────
        virtual function void do_copy (uvm_object rhs);
            hazard_item other;
            if(!$cast(other, rhs)) begin
                `uvm_fatal(get_type_name(), "rhs is not a hazard_item")
                return;
            end
            
            super.do_copy(rhs);
            this.Rs1E = other.Rs1E;
            this.Rs2E = other.Rs2E;
            this.RdE = other.RdE;
            this.Rs1D = other.Rs1D;
            this.Rs2D = other.Rs2D;
            this.RdM = other.RdM;
            this.RdW = other.RdW;
            this.RegWriteM = other.RegWriteM;
            this.RegWriteW = other.RegWriteW;
            this.SelectorE = other.SelectorE;
            this.PCSrcE = other.PCSrcE;
            this.TrapIsSet = other.TrapIsSet;
            this.TrapTakenM = other.TrapTakenM;
            this.SerializeM = other.SerializeM;
            this.RdFM = other.RdFM;
            this.RdFW = other.RdFW;
            this.Rs1FE = other.Rs1FE;
            this.Rs2FE = other.Rs2FE;
            this.Rs3FE = other.Rs3FE;
            this.RdFE = other.RdFE;
            this.Rs1FD = other.Rs1FD;
            this.Rs2FD = other.Rs2FD;
            this.Rs3FD = other.Rs3FD;
            this.FpLoadE = other.FpLoadE;
            this.FpReadsD = other.FpReadsD;
            this.FPURegWriteM = other.FPURegWriteM;
            this.FPURegWriteW = other.FPURegWriteW;
            this.FPUValidE = other.FPUValidE;
            this.FPUDoneE = other.FPUDoneE;
            this.ICacheHit = other.ICacheHit;
            this.DCacheHit = other.DCacheHit;
            this.FenceIBusyM = other.FenceIBusyM;
            this.FenceIFlush = other.FenceIFlush;
            this.WfiStallE = other.WfiStallE;
            this.PTWBusy = other.PTWBusy;
            this.ITLBWaitF = other.ITLBWaitF;

            this.ForwardAE = other.ForwardAE;
            this.ForwardBE = other.ForwardBE;
            this.StallD = other.StallD;
            this.StallF = other.StallF;
            this.FlushE = other.FlushE;
            this.FlushD = other.FlushD;
            this.StallE = other.StallE;
            this.StallM = other.StallM;
            this.StallW = other.StallW;
            this.FlushM = other.FlushM;
            this.FlushW = other.FlushW;
            this.ForwardFloatingAE = other.ForwardFloatingAE;
            this.ForwardFloatingBE = other.ForwardFloatingBE;
            this.ForwardFloatingCE = other.ForwardFloatingCE;
        endfunction:do_copy

        // ── UVM do_copy ──────────────────────────────────────────────────
        virtual function void copy_inputs (uvm_object rhs);
            hazard_item other;
            if(!$cast(other, rhs)) begin
                `uvm_fatal(get_type_name(), "rhs is not a hazard_item")
                return;
            end
            
            this.Rs1E = other.Rs1E;
            this.Rs2E = other.Rs2E;
            this.RdE = other.RdE;
            this.Rs1D = other.Rs1D;
            this.Rs2D = other.Rs2D;
            this.RdM = other.RdM;
            this.RdW = other.RdW;
            this.RegWriteM = other.RegWriteM;
            this.RegWriteW = other.RegWriteW;
            this.SelectorE = other.SelectorE;
            this.PCSrcE = other.PCSrcE;
            this.TrapIsSet = other.TrapIsSet;
            this.TrapTakenM = other.TrapTakenM;
            this.SerializeM = other.SerializeM;
            this.RdFM = other.RdFM;
            this.RdFW = other.RdFW;
            this.Rs1FE = other.Rs1FE;
            this.Rs2FE = other.Rs2FE;
            this.Rs3FE = other.Rs3FE;
            this.RdFE = other.RdFE;
            this.Rs1FD = other.Rs1FD;
            this.Rs2FD = other.Rs2FD;
            this.Rs3FD = other.Rs3FD;
            this.FpLoadE = other.FpLoadE;
            this.FpReadsD = other.FpReadsD;
            this.FPURegWriteM = other.FPURegWriteM;
            this.FPURegWriteW = other.FPURegWriteW;
            this.FPUValidE = other.FPUValidE;
            this.FPUDoneE = other.FPUDoneE;
            this.ICacheHit = other.ICacheHit;
            this.DCacheHit = other.DCacheHit;
            this.FenceIBusyM = other.FenceIBusyM;
            this.FenceIFlush = other.FenceIFlush;
            this.WfiStallE = other.WfiStallE;
            this.PTWBusy = other.PTWBusy;
            this.ITLBWaitF = other.ITLBWaitF;
        endfunction:copy_inputs


    endclass: hazard_item



endpackage:hazard_item_pkg
