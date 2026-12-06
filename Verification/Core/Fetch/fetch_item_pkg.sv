// =============================================================================
// fetch_item_pkg.sv
// -----------------------------------------------------------------------------
// Fetch stage sequence item package for UVM verification.
//
// Stimulus: PCF is halfword aligned (Unpriv §27.1, IALIGN = 16). The driver
// follows the pipeline contract: after a redirect (FlushD) or when Seq = 0 the
// PC is the item's PcKind target, else it is the sequential PC (PCPlus4F).
// Targets sit in the program, anywhere, at a halfword inside a grain
// (straddle start), or just below a line or page boundary (fetch_code_pkg).
// =============================================================================
package fetch_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import fetch_code_pkg::*;

    typedef enum bit [2:0] {K_ANY, K_IMAGE, K_WORD, K_LINE, K_PAGE} pc_kind_t;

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
        rand vm_mode_t                      SatpMode;   // Sv32 on RV32; Sv39 / Sv48 / Sv57 on RV64
        rand logic [MMU_ASID_W-1:0]         SatpAsid;
        rand logic                          MStatusSUM;
        rand logic                          MStatusMXR;
        rand logic                          TLBFlush;   // SFENCE.VMA or satp MODE change (one-cycle pulse)
        rand logic                          TLBFlushAnyVA;      // rs1 value == 0
        rand logic                          TLBFlushAnyAsid;    // rs2 value == 0
        rand logic [MMU_VPN_W-1:0]          TLBFlushVPN;
        rand logic [MMU_ASID_W-1:0]         TLBFlushAsid;
        rand bit [1:0]                      VaKind;     // 0: in RAM, 1: random, 2: canonical anywhere, 3: one bit off canonical
        rand bit                            FlushNear;  // flush VPN = the fetched page
        rand pc_kind_t                      PcKind;     // target class of a redirect
        rand bit                            Seq;        // 1: sequential PC unless a redirect just happened
        rand bit [4:0]                      Slot;       // boundary index of K_LINE / K_PAGE targets
        rand bit [1:0]                      Back;       // target = boundary - 2 * (Back + 1)
        logic                               StallBit;   // observed stall request
        logic                               FlushBit;   // observed flush request

        // Walker answer (driven by the fetch_top walker stand-in, observed)
        logic                               RefillI;
        logic [MMU_VPN_W-1:0]               RefillVPN;
        logic [MMU_PPN_W-1:0]               RefillPPN;
        logic [2:0]                         RefillLevel;
        logic [6:0]                         RefillFlags;     // {G, D, A, U, X, W, R}
        logic [MMU_ASID_W-1:0]              RefillAsid;
        logic                               FaultI;
        logic                               FaultAccI;
        logic                               FenceIM;         // tied low in fetch_top

        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4D;
        logic [INSTR_WIDTH-1:0]             InstructionD;
        logic                               ValidD;
        logic                               FetchExcD;
        exc_cause_t                         FetchExcCauseD;
        logic [FINAL_DATA_WIDTH-1:0]        PCPlus4F;
        logic                               CacheHitF;
        logic                               ITLBMissF;
        logic                               FaultClearI;
        logic                               IsCompressedD;   // IF/ID instruction is 16 bits long
        logic                               FetchExcHiD;     // its fetch fault hit the second parcel
        logic [FINAL_DATA_WIDTH-1:0]        FetchVAddrF;     // address of this fetch access
        logic                               CacheHitRawF;    // I-cache hit of this access (cache view, never driven)
        logic [15:0]                        ParcelF;         // parcel read by this access (coverage only)

        // Coverage view of the ITLB (tied by fetch_top, never compared)
        logic                               ITLBHit;
        logic                               ITLBVAFault;
        logic [2:0]                         HitLevel;
        logic [2:0]                         HitClass;   // 0 none, 1 G page other ASID, 2 G page same ASID, 3 ASID match, 4 VPN only (ASID miss)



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

        // Parcel aligned (Unpriv §27.1: IALIGN = 16)
        constraint ProgramCounter
        {
            PCF[0] == 1'b0;
        }

        // Targets: anywhere (VaKinds), in the program, a straddle start (bit 1 set), just below a
        // line boundary of the window or a page boundary of the RAM. Sequential flow dominates so
        // that straddles are reached in straight-line code (buffer hit) and after redirects (miss).
        constraint PcKinds
        {
            PcKind dist {K_ANY:=3, K_IMAGE:=3, K_WORD:=2, K_LINE:=2, K_PAGE:=2};
            Seq dist {0:=1, 1:=9};
            Back dist {0:=2, 1:=1, 2:=1};
            (PcKind != K_ANY) -> (VaKind == 0);
            (PcKind == K_IMAGE) -> (PCF < 2048);
            (PcKind == K_WORD) -> (PCF[1] == 1'b1);
            (PcKind == K_LINE) -> (Slot < LINE_SLOTS);
            (PcKind == K_LINE) -> (PCF == FINAL_DATA_WIDTH'(WINDOW_BASE + LINE_BYTES * int'(Slot) - 2 * (int'(Back) + 1)));
            (PcKind == K_PAGE) -> (Slot < RAM_PAGES);
            (PcKind == K_PAGE) -> (PCF == FINAL_DATA_WIDTH'(PAGE_BYTES * (int'(Slot) + 1) - 2 * (int'(Back) + 1)));
        }

        // VaKind: in RAM (Bare: fetch ok; translated: the walker picks the PA), random 64-bit
        // (non-canonical when translated), canonical anywhere, canonical with the top bit flipped
        constraint VaKinds
        {
            VaKind dist {0:=6, 1:=1, 2:=2, 3:=1};
            (FINAL_DATA_WIDTH == 32) -> (VaKind inside {0, 1});
            (VaKind == 0) -> ((PCF >> FINAL_ADDR_WIDTH) == 0);
            (VaKind == 1) -> ((PCF >> FINAL_ADDR_WIDTH) != 0);
            (VaKind == 2) -> (SatpMode == Sv39) -> (($signed(PCF) >>> 38) inside {0, -1});
            (VaKind == 2) -> (SatpMode == Sv48) -> (($signed(PCF) >>> 47) inside {0, -1});
            (VaKind == 2) -> (SatpMode == Sv57) -> (($signed(PCF) >>> 56) inside {0, -1});
            (VaKind == 3) -> (SatpMode == Sv39) -> (PCF[FINAL_DATA_WIDTH-1] != ((PCF >> 38) & 1));
            (VaKind == 3) -> (SatpMode == Sv48) -> (PCF[FINAL_DATA_WIDTH-1] != ((PCF >> 47) & 1));
            (VaKind == 3) -> (SatpMode == Sv57) -> (PCF[FINAL_DATA_WIDTH-1] != ((PCF >> 56) & 1));
        }

        constraint FlushProb
        {
            FlushD dist {0:=17,1:=3};
        }

        // Sv32 on RV32; Sv39 / Sv48 / Sv57 on RV64 (Bare is common enough to keep its checks).
        // SUM/MXR toggle freely, a flush is rare, ASIDs come from a pool of four
        constraint Mmu
        {
            if (FINAL_DATA_WIDTH == 32)
                SatpMode dist {Sv32:=3, Bare:=1};
            else
                SatpMode dist {Sv39:=2, Sv48:=2, Sv57:=2, Bare:=1};
            TLBFlush dist {0:=95, 1:=5};
            SatpAsid      inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            TLBFlushAsid  inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            TLBFlushAnyVA   dist {0:=1, 1:=1};
            TLBFlushAnyAsid dist {0:=1, 1:=1};
            FlushNear dist {0:=1, 1:=1};
            FlushNear  -> (TLBFlushVPN == PCF[MMU_VPN_W+11:12]);
            !FlushNear -> (TLBFlushVPN inside {[0:31]});
        }

        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0d | PCF = %0h | StallD = %0d | FlushD = %0d  
            Outputs: CacheHitF = %0d | PCPlus4D = %0h | InstructionD = %0h | PCPlus4F = %0h | FetchVAddrF = %0h | IsCompressedD = %0d | FetchExcHiD = %0d",
            rst,PCF,StallD,FlushD,
            CacheHitF,PCPlus4D,InstructionD,PCPlus4F,FetchVAddrF,IsCompressedD,FetchExcHiD);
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
                 (this.ValidD === other.ValidD) && (this.PCPlus4F === other.PCPlus4F) &&
                 (this.IsCompressedD === other.IsCompressedD) && (this.FetchExcHiD === other.FetchExcHiD) &&
                 (this.FetchVAddrF === other.FetchVAddrF) && (this.CacheHitF === other.CacheHitF) &&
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
                `uvm_info(get_type_name(), {"PCPlus4F mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.PCPlus4F, this.PCPlus4F)}, UVM_LOW)
            if(this.IsCompressedD !== other.IsCompressedD)
                `uvm_info(get_type_name(), {"IsCompressedD mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.IsCompressedD, this.IsCompressedD)}, UVM_LOW)
            if(this.FetchExcHiD !== other.FetchExcHiD)
                `uvm_info(get_type_name(), {"FetchExcHiD mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.FetchExcHiD, this.FetchExcHiD)}, UVM_LOW)
            if(this.FetchVAddrF !== other.FetchVAddrF)
                `uvm_info(get_type_name(), {"FetchVAddrF mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.FetchVAddrF, this.FetchVAddrF)}, UVM_LOW)
            if(this.CacheHitF !== other.CacheHitF)
                `uvm_info(get_type_name(), {"CacheHitF mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.CacheHitF, this.CacheHitF)}, UVM_LOW)
            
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
            this.SatpAsid = other.SatpAsid;
            this.TLBFlushAnyVA = other.TLBFlushAnyVA;
            this.TLBFlushAnyAsid = other.TLBFlushAnyAsid;
            this.TLBFlushVPN = other.TLBFlushVPN;
            this.TLBFlushAsid = other.TLBFlushAsid;
            this.RefillI = other.RefillI;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillLevel = other.RefillLevel;
            this.RefillAsid = other.RefillAsid;
            this.RefillFlags = other.RefillFlags;
            this.FaultI = other.FaultI;
            this.FaultAccI = other.FaultAccI;
            this.FenceIM = other.FenceIM;
            this.PcKind = other.PcKind;
            this.Seq = other.Seq;
            this.Slot = other.Slot;
            this.Back = other.Back;

            this.CacheHitF = other.CacheHitF;
            this.IsCompressedD = other.IsCompressedD;
            this.FetchExcHiD = other.FetchExcHiD;
            this.FetchVAddrF = other.FetchVAddrF;
            this.CacheHitRawF = other.CacheHitRawF;
            this.ParcelF = other.ParcelF;
            this.PCPlus4D = other.PCPlus4D;
            this.InstructionD = other.InstructionD;
            this.ValidD = other.ValidD;
            this.FetchExcD = other.FetchExcD;
            this.FetchExcCauseD = other.FetchExcCauseD;
            this.PCPlus4F = other.PCPlus4F;
            this.ITLBMissF = other.ITLBMissF;
            this.FaultClearI = other.FaultClearI;
            this.ITLBHit = other.ITLBHit;
            this.ITLBVAFault = other.ITLBVAFault;
            this.HitLevel = other.HitLevel;
            this.HitClass = other.HitClass;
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
            this.SatpAsid = other.SatpAsid;
            this.TLBFlushAnyVA = other.TLBFlushAnyVA;
            this.TLBFlushAnyAsid = other.TLBFlushAnyAsid;
            this.TLBFlushVPN = other.TLBFlushVPN;
            this.TLBFlushAsid = other.TLBFlushAsid;
            this.RefillI = other.RefillI;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillLevel = other.RefillLevel;
            this.RefillAsid = other.RefillAsid;
            this.RefillFlags = other.RefillFlags;
            this.FaultI = other.FaultI;
            this.FaultAccI = other.FaultAccI;
        endfunction:copy_inputs


    endclass: fetch_item



endpackage:fetch_item_pkg
