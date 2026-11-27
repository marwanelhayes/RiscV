// =============================================================================
// tlb_item_pkg.sv
// -----------------------------------------------------------------------------
// TLB sequence item: one cycle of lookup, refill and flush inputs plus the
// sampled outputs. VPN/address fields are drawn from small pools so lookups,
// refills and megapage overlaps collide often.
// =============================================================================
package tlb_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int TLB_ENTRIES = 8;     // matches the DUT's ENTRIES

    class tlb_item extends uvm_sequence_item;

        `uvm_object_utils(tlb_item)

        function new (string name = "tlb_item");
            super.new(name);
        endfunction: new

        rand logic        rst;
        rand logic [31:0] VAddr;
        rand logic        IsFetch;
        rand logic        IsStore;
        rand priv_mode_t  Mode;
        rand logic        Sum;
        rand logic        Mxr;
        rand logic        RefillEn;
        rand logic [19:0] RefillVPN;
        rand logic [21:0] RefillPPN;
        rand logic        RefillMega;
        rand logic [5:0]  RefillFlags;
        rand logic        FlushAll;

        logic        TLBHit;
        logic [33:0] PAddr;
        logic        PageFault;
        // RTL-internal, coverage only (not compared); valid with TLBHit
        int          HitIdx;
        logic [5:0]  HitFlags;
        logic        HitMega;

        constraint LowResetProb  { rst dist {0:=1, 1:=100}; }
        constraint LowFlushProb  { FlushAll dist {0:=24, 1:=1}; }
        constraint RefillProb    { RefillEn dist {0:=7, 1:=1}; }
        constraint OneAccessType { !(IsFetch && IsStore); }
        constraint UserOrSuper   { Mode inside {UserMode, SupervisorMode}; }
        constraint VpnPool
        {
            VAddr[31:22]     inside {10'h000, 10'h001, 10'h2AA, 10'h3FF};
            VAddr[21:12]     inside {10'h000, 10'h001, 10'h155, 10'h3FF};
            RefillVPN[19:10] inside {10'h000, 10'h001, 10'h2AA, 10'h3FF};
            RefillVPN[9:0]   inside {10'h000, 10'h001, 10'h155, 10'h3FF};
        }
        constraint FlagBias
        {
            foreach (RefillFlags[i]) RefillFlags[i] dist {1:=3, 0:=1};
            RefillMega dist {0:=3, 1:=1};
        }

        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0b | VAddr = %0h | IsFetch = %0b | IsStore = %0b | Mode = %s | Sum = %0b | Mxr = %0b | RefillEn = %0b | RefillVPN = %0h | RefillPPN = %0h | RefillMega = %0b | RefillFlags = %06b | FlushAll = %0b
            Outputs: TLBHit = %0b | PAddr = %0h | PageFault = %0b | HitIdx = %0d | HitFlags = %06b | HitMega = %0b",
            rst,VAddr,IsFetch,IsStore,Mode.name(),Sum,Mxr,RefillEn,RefillVPN,RefillPPN,RefillMega,RefillFlags,FlushAll,
            TLBHit,PAddr,PageFault,HitIdx,HitFlags,HitMega);
        endfunction: convert2str

        // PAddr and PageFault are only defined on a hit
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            tlb_item other;
            bit ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a tlb_item")
                return 1'b0;
            end

            ok = super.do_compare(rhs, comparer) && (this.TLBHit === other.TLBHit);
            if(this.TLBHit !== other.TLBHit)
                `uvm_info(get_type_name(), $sformatf("TLBHit mismatch: Expected: %0b, Actual: %0b", other.TLBHit, this.TLBHit), UVM_LOW)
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
            this.HitIdx = other.HitIdx;
            this.HitFlags = other.HitFlags;
            this.HitMega = other.HitMega;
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
            this.RefillEn = other.RefillEn;
            this.RefillVPN = other.RefillVPN;
            this.RefillPPN = other.RefillPPN;
            this.RefillMega = other.RefillMega;
            this.RefillFlags = other.RefillFlags;
            this.FlushAll = other.FlushAll;
        endfunction:copy_inputs

    endclass: tlb_item

endpackage:tlb_item_pkg
