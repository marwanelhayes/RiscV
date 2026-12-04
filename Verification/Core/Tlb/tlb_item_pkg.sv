// =============================================================================
// tlb_item_pkg.sv
// -----------------------------------------------------------------------------
// TLB sequence item: one cycle of lookup, refill and flush inputs plus the
// sampled outputs. Addresses are built from per-level index chunks drawn from
// a small pool so lookups, refills and superpage overlaps collide often; ASIDs
// come from a pool of four. SatpMode follows the XLEN: Sv32 on RV32,
// Sv39/Sv48/Sv57 on RV64 (Bare is rare).
// =============================================================================
package tlb_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int TLB_MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;   // Sv57 leaf / Sv32 megapage
    localparam int VPN_CHUNKS    = MMU_VPN_W / MMU_IDX_W;              // VPN levels: 5 / 2

    class tlb_item extends uvm_sequence_item;

        `uvm_object_utils(tlb_item)

        function new (string name = "tlb_item");
            super.new(name);
        endfunction: new

        rand logic        rst;
        rand logic [FINAL_DATA_WIDTH-1:0] VAddr;
        rand logic IsFetch;
        rand logic IsStore;
        rand priv_mode_t Mode;
        rand logic Sum;
        rand logic Mxr;
        rand vm_mode_t SatpMode;
        rand logic [MMU_ASID_W-1:0] SatpAsid;
        rand logic RefillEn;
        rand logic [MMU_VPN_W-1:0] RefillVPN;
        rand logic [MMU_PPN_W-1:0] RefillPPN;
        rand logic [2:0] RefillLevel;
        rand logic [6:0] RefillFlags;
        rand logic [MMU_ASID_W-1:0] RefillAsid;
        rand logic FlushEn;
        rand logic FlushAnyVA;
        rand logic FlushAnyAsid;
        rand logic [FINAL_DATA_WIDTH-1:0] FlushVA;
        rand logic [MMU_ASID_W-1:0] FlushAsid;
        rand bit          Canon;              // helper: force a canonical VAddr for SatpMode
        rand bit          Chunk [VPN_CHUNKS]; // helper: dummy array to unroll the pool constraint

        logic                TLBHit;
        logic [MMU_PA_W-1:0] PAddr;
        logic                PageFault;
        logic                VAFault;
        int                  HitIdx;
        logic [5:0]          HitFlags;
        logic [2:0]          HitLevel;
        logic [1:0]          VpnClass;
        logic [2:0]          VpnLevel;
        logic                FlushHitG;
        logic                FlushMissG;
        logic                FlushHitN;
        logic                FlushMissN;

        constraint LowResetProb  { rst dist {0:=1, 1:=100}; }
        constraint FlushProb     { FlushEn dist {0:=20, 1:=1}; FlushAnyVA dist {0:=1, 1:=1}; FlushAnyAsid dist {0:=1, 1:=1}; }
        constraint RefillProb    { RefillEn dist {0:=3, 1:=1}; }
        constraint OneAccessType { !(IsFetch && IsStore); }
        constraint UserOrSuper   { Mode inside {UserMode, SupervisorMode}; }
        constraint ModeByXlen
        {
            if (FINAL_DATA_WIDTH == 32)
                SatpMode dist {Sv32:=15, Bare:=1};
            else
                SatpMode dist {Sv39:=5, Sv48:=5, Sv57:=5, Bare:=1};
        }
        constraint AsidPool
        {
            SatpAsid     inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            RefillAsid   inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            FlushAsid    inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
        }
        constraint VpnPool
        {
            foreach (Chunk[k])
            {
                VAddr[12 + k*MMU_IDX_W +: MMU_IDX_W]   dist {0:=4, 1:=1, MMU_IDX_W'(9'h155):=1, {MMU_IDX_W{1'b1}}:=4};
                FlushVA[12 + k*MMU_IDX_W +: MMU_IDX_W] dist {0:=4, 1:=1, MMU_IDX_W'(9'h155):=1, {MMU_IDX_W{1'b1}}:=4};
                RefillVPN[k*MMU_IDX_W +: MMU_IDX_W]    dist {0:=4, 1:=1, MMU_IDX_W'(9'h155):=1, {MMU_IDX_W{1'b1}}:=4};
            }
        }
        // VAddr[63:va_bits-1] all equal: the arithmetic shift leaves 0 or -1
        constraint CanonVa
        {
            (Canon && SatpMode == Sv39) -> (($signed(VAddr) >>> 38) inside {0, -1});
            (Canon && SatpMode == Sv48) -> (($signed(VAddr) >>> 47) inside {0, -1});
            (Canon && SatpMode == Sv57) -> (($signed(VAddr) >>> 56) inside {0, -1});
            Canon dist {0:=1, 1:=2};
        }
        constraint FlagBias
        {
            foreach (RefillFlags[i]) RefillFlags[i] dist {1:=3, 0:=1};
            RefillFlags[6] dist {1:=1, 0:=3};       // G
            RefillLevel inside {[0:TLB_MAX_LEVEL]};
            RefillLevel dist {0:=3, [1:TLB_MAX_LEVEL]:/3};
        }

        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0b | VAddr = %0h | IsFetch = %0b | IsStore = %0b | Mode = %s | Sum = %0b | Mxr = %0b | SatpMode = %s | SatpAsid = %0h | RefillEn = %0b | RefillVPN = %0h | RefillPPN = %0h | RefillLevel = %0d | RefillFlags = %07b | RefillAsid = %0h | FlushEn = %0b | FlushAnyVA = %0b | FlushAnyAsid = %0b | FlushVA = %0h | FlushAsid = %0h
            Outputs: TLBHit = %0b | PAddr = %0h | PageFault = %0b | VAFault = %0b | HitIdx = %0d | HitFlags = %06b | HitLevel = %0d",
            rst,VAddr,IsFetch,IsStore,Mode.name(),Sum,Mxr,SatpMode.name(),SatpAsid,RefillEn,RefillVPN,RefillPPN,RefillLevel,RefillFlags,RefillAsid,FlushEn,FlushAnyVA,FlushAnyAsid,FlushVA,FlushAsid,
            TLBHit,PAddr,PageFault,VAFault,HitIdx,HitFlags,HitLevel);
        endfunction: convert2str

        // PAddr and PageFault are only defined on a hit; VAFault always
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            tlb_item other;
            bit ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a tlb_item")
                return 1'b0;
            end

            ok = super.do_compare(rhs, comparer) && (this.TLBHit === other.TLBHit) && (this.VAFault === other.VAFault);
            if(this.TLBHit !== other.TLBHit)
                `uvm_info(get_type_name(), $sformatf("TLBHit mismatch: Expected: %0b, Actual: %0b", other.TLBHit, this.TLBHit), UVM_LOW)
            if(this.VAFault !== other.VAFault)
                `uvm_info(get_type_name(), $sformatf("VAFault mismatch: Expected: %0b, Actual: %0b", other.VAFault, this.VAFault), UVM_LOW)
            if(other.TLBHit === 1'b1)
            begin
                ok = ok && (this.PAddr === other.PAddr) && (this.PageFault === other.PageFault);
                if(this.PAddr !== other.PAddr)
                    `uvm_info(get_type_name(), $sformatf("PAddr mismatch: Expected: %0h, Actual: %0h", other.PAddr, this.PAddr), UVM_LOW)
                if(this.PageFault !== other.PageFault)
                    `uvm_info(get_type_name(), $sformatf("PageFault mismatch: Expected: %0b, Actual: %0b", other.PageFault, this.PageFault), UVM_LOW)
            end
            return ok;
        endfunction:do_compare

        virtual function void do_copy (uvm_object rhs);
            tlb_item other;
            if(!$cast(other, rhs)) begin
                `uvm_fatal(get_type_name(), "rhs is not a tlb_item")
                return;
            end
            super.do_copy(rhs);
            copy_inputs(rhs);
            this.TLBHit = other.TLBHit;
            this.PAddr = other.PAddr;
            this.PageFault = other.PageFault;
            this.VAFault = other.VAFault;
            this.HitIdx = other.HitIdx;
            this.HitFlags = other.HitFlags;
            this.HitLevel = other.HitLevel;
            this.VpnClass = other.VpnClass;
            this.VpnLevel = other.VpnLevel;
            this.FlushHitG = other.FlushHitG;
            this.FlushMissG = other.FlushMissG;
            this.FlushHitN = other.FlushHitN;
            this.FlushMissN = other.FlushMissN;
        endfunction:do_copy

        virtual function void copy_inputs (uvm_object rhs);
            tlb_item other;
            if(!$cast(other, rhs)) begin
                `uvm_fatal(get_type_name(), "rhs is not a tlb_item")
                return;
            end
            this.rst = other.rst;
            this.VAddr = other.VAddr;
            this.IsFetch = other.IsFetch;
            this.IsStore = other.IsStore;
            this.Mode = other.Mode;
            this.Sum = other.Sum;
            this.Mxr = other.Mxr;
            this.SatpMode = other.SatpMode;
            this.SatpAsid = other.SatpAsid;
            this.RefillEn = other.RefillEn;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillLevel = other.RefillLevel;
            this.RefillFlags = other.RefillFlags;
            this.RefillAsid = other.RefillAsid;
            this.FlushEn = other.FlushEn;
            this.FlushAnyVA = other.FlushAnyVA;
            this.FlushAnyAsid = other.FlushAnyAsid;
            this.FlushVA = other.FlushVA;
            this.FlushAsid = other.FlushAsid;
        endfunction:copy_inputs

    endclass: tlb_item

endpackage:tlb_item_pkg
