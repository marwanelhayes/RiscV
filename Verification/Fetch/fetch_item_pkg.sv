// =============================================================================
// fetch_item_pkg.sv
// -----------------------------------------------------------------------------
// Fetch stage sequence item package for UVM verification.
// =============================================================================
package fetch_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    class fetch_item extends uvm_sequence_item;

        
        `uvm_object_utils(fetch_item)

        function new (string name = "fetch_item");
            super.new(name);
        endfunction: new
        
        rand logic                          rst;
        rand priv_mode_t PrivMode;
        rand logic [7:0] PmpCfg [PMP_ENTRIES];
        rand logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
        rand logic [FINAL_DATA_WIDTH-1:0]   PCF;
        rand logic                          StallD;
        rand logic                          FlushD;
        rand logic                          SatpMode;   // satp.MODE = Sv32
        rand logic                          MStatusSUM;
        rand logic                          MStatusMXR;
        rand logic                          TLBFlush;   // SFENCE.VMA or satp write (one-cycle pulse)
        logic                               StallBit;   // observed stall request
        logic                               FlushBit;   // observed flush request

        // Walker answer (driven by the fetch_top walker stand-in, observed)
        logic                               RefillI;
        logic [19:0]                        RefillVPN;
        logic [21:0]                        RefillPPN;
        logic                               RefillMega;
        logic [5:0]                         RefillFlags;
        logic                               FaultI;
        logic                               FaultAccI;

        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4D;
        logic [INSTR_WIDTH-1:0]             InstructionD;
        logic                               ValidD;
        logic                               FetchExcD;
        exc_cause_t                         FetchExcCauseD;
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4F;
        logic                               CacheHitF;
        logic                               ITLBMissF;
        logic                               FaultClearI;



        constraint PmpProfile
        {
            foreach (PmpCfg[i])
                if (i == 0)
                    PmpCfg[i] inside {8'h18, 8'h19, 8'h1b, 8'h1c, 8'h1f, 8'h98, 8'h9f};
                else
                    PmpCfg[i] == 0;
            foreach (PmpAddr[i])
                PmpAddr[i] == ((i == 0) ? '1 : '0);
        }

        //Insert random resets at random times
        constraint LowResetProb
        {
            rst dist {0:=5,1:=200};
        }

        //Register destination cannot be zero in write
        constraint ProgramCounter
        {
            PCF[1:0] == 2'b00;
        }

        // Most PCs are inside RAM; the rest are fetch access faults (no I-cache request)
        constraint InRam
        {
            ((PCF >> FINAL_ADDR_WIDTH) == 0) dist {1:=9, 0:=1};
        }

        constraint FlushProb
        {
            FlushD dist {0:=180,1:=20};
        }

        // Sv32 exists on RV32 only; SUM/MXR toggle freely, a flush is rare
        constraint Mmu
        {
            if (FINAL_DATA_WIDTH == 64)
            {
                !SatpMode;
                !MStatusSUM;
                !MStatusMXR;
                !TLBFlush;
            }
            TLBFlush dist {0:=97, 1:=3};
        }

        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0d | PCF = %0h | StallD = %0d | FlushD = %0d  
            Outputs: CacheHitF = %0d | PCPlus4D = %0h | InstructionD = %0h | PCPlus4F = %0h",
            rst,PCF,StallD,FlushD,
            CacheHitF,PCPlus4D,InstructionD,PCPlus4F);
        endfunction: convert2str

        // ── UVM do_compare (Verification Methodology pattern) ────────────────
        // Field-by-field equality check used by the scoreboard's
        // expected.compare(actual) call.
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            fetch_item other;
            bit ok;
            bit super_ok;
            
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a fetch_item")
                return 1'b0;
            end
            
            super_ok  = super.do_compare(rhs, comparer);
            ok = super_ok && (this.PCPlus4D == other.PCPlus4D) && (this.InstructionD == other.InstructionD) &&
                 (this.ValidD === other.ValidD) && (this.PCPlus4F == other.PCPlus4F) &&
                 (this.FetchExcD === other.FetchExcD) && (this.FetchExcCauseD === other.FetchExcCauseD) &&
                 (this.ITLBMissF === other.ITLBMissF) && (this.FaultClearI === other.FaultClearI);
            if(this.ValidD !== other.ValidD)
                `uvm_info(get_type_name(), {"ValidD mismatch: ", $sformatf("Expected: %0d Actual: %0d", this.ValidD, other.ValidD)}, UVM_LOW)

            if(this.FetchExcD !== other.FetchExcD)
                `uvm_info(get_type_name(), {"FetchExcD mismatch: ", $sformatf("Expected: %0d Actual: %0d", this.FetchExcD, other.FetchExcD)}, UVM_LOW)
            if(this.FetchExcCauseD !== other.FetchExcCauseD)
                `uvm_info(get_type_name(), {"FetchExcCauseD mismatch: ", $sformatf("Expected: %s Actual: %s", other.FetchExcCauseD.name(), this.FetchExcCauseD.name())}, UVM_LOW)
            if(this.ITLBMissF !== other.ITLBMissF)
                `uvm_info(get_type_name(), {"ITLBMissF mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.ITLBMissF, this.ITLBMissF)}, UVM_LOW)
            if(this.FaultClearI !== other.FaultClearI)
                `uvm_info(get_type_name(), {"FaultClearI mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.FaultClearI, this.FaultClearI)}, UVM_LOW)

            if(this.PCPlus4D !== other.PCPlus4D)
                `uvm_info(get_type_name(), {"PCPlus4D mismatch: ", $sformatf("Expected: %0h Actual: %0h", this.PCPlus4D, other.PCPlus4D)}, UVM_LOW)
            if(this.InstructionD !== other.InstructionD)
                `uvm_info(get_type_name(), {"InstructionD mismatch: ", $sformatf("Expected: %0h Actual: %0h", this.InstructionD, other.InstructionD)}, UVM_LOW)
            if(this.PCPlus4F !== other.PCPlus4F)
                `uvm_info(get_type_name(), {"PCPlus4F mismatch: ", $sformatf("Expected: %0h Actual: %0h", this.PCPlus4F, other.PCPlus4F)}, UVM_LOW)
            
            return ok;
        endfunction:do_compare

        virtual function void do_copy (uvm_object rhs);
            fetch_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a fetch_item")
                return;
            end
            super.do_copy(rhs);
            this.PrivMode = other.PrivMode;
            this.PmpCfg = other.PmpCfg;
            this.PmpAddr = other.PmpAddr;
            this.rst = other.rst;
            this.PCF = other.PCF;
            this.StallD = other.StallD;
            this.FlushD = other.FlushD;
            this.StallBit = other.StallBit;
            this.FlushBit = other.FlushBit;
            this.SatpMode = other.SatpMode;
            this.MStatusSUM = other.MStatusSUM;
            this.MStatusMXR = other.MStatusMXR;
            this.TLBFlush = other.TLBFlush;
            this.RefillI = other.RefillI;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillMega = other.RefillMega;
            this.RefillFlags = other.RefillFlags;
            this.FaultI = other.FaultI;
            this.FaultAccI = other.FaultAccI;


            this.CacheHitF = other.CacheHitF;
            this.PCPlus4D = other.PCPlus4D;
            this.InstructionD = other.InstructionD;
            this.ValidD = other.ValidD;
            this.FetchExcD = other.FetchExcD;
            this.FetchExcCauseD = other.FetchExcCauseD;
            this.PCPlus4F = other.PCPlus4F;
            this.ITLBMissF = other.ITLBMissF;
            this.FaultClearI = other.FaultClearI;
        endfunction:do_copy

        virtual function void copy_inputs (uvm_object rhs);
            fetch_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a fetch_item")
                return;
            end
            this.PrivMode = other.PrivMode;
            this.PmpCfg = other.PmpCfg;
            this.PmpAddr = other.PmpAddr;
            this.rst = other.rst;
            this.PCF = other.PCF;
            this.StallD = other.StallD;
            this.FlushD = other.FlushD;
            this.StallBit = other.StallBit;
            this.FlushBit = other.FlushBit;
            this.SatpMode = other.SatpMode;
            this.MStatusSUM = other.MStatusSUM;
            this.MStatusMXR = other.MStatusMXR;
            this.TLBFlush = other.TLBFlush;
            this.RefillI = other.RefillI;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillMega = other.RefillMega;
            this.RefillFlags = other.RefillFlags;
            this.FaultI = other.FaultI;
            this.FaultAccI = other.FaultAccI;
        endfunction:copy_inputs


    endclass: fetch_item



endpackage:fetch_item_pkg
