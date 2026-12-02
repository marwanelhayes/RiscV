// =============================================================================
// ptw_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// PTW functional coverage: one covergroup sampled on every completed walk.
//
// Covers the served side, the outcome, satp mode, ASID, request priority (data
// first, instruction second), latency and fault hold time, and one cross-like
// coverpoint over {mode, outcome, level, side}: refill at every page size,
// each fault rule at every level it can occur at (V=0, R0W1, pointer at level 0,
// non-leaf D/A/U, misaligned superpage per level, N / PBMT / reserved bits on RV64,
// PTE-read access fault per level). The case list is built per XLEN with a
// `with` clause: Sv32 only on RV32, Sv39/48/57 only on RV64, levels below the
// mode's level count, no N/PBMT/reserved on RV32.
// The walker does not check permission, A/D or PPN range: those are TLB and PMP
// rules (B5.1, B5.3).
// =============================================================================
package ptw_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import ptw_item_pkg::*;

    class ptw_subscriber extends uvm_subscriber #(ptw_item);

        `uvm_component_utils(ptw_subscriber)

        ptw_item sub_item;

        covergroup cvr_grp();

            Side_cg: coverpoint sub_item.Side { bins instr = {0}; bins data = {1}; }

            Kind_cg: coverpoint sub_item.Kind
            {
                bins refill     = {K_REFILL};
                bins page_fault = {K_PAGE};
                bins acc_fault  = {K_ACC};
            }

            Mode_cg: coverpoint sub_item.SatpMode
            {
                bins mode[] = {Sv32, Sv39, Sv48, Sv57} with (FINAL_DATA_WIDTH == 32 ? item == Sv32 : item != Sv32);
            }

            Asid_cg: coverpoint sub_item.SatpAsid
            {
                bins zero = {0};
                bins low  = {[1:255]};
                bins high = {[256:$]};
            }

            Level_cg: coverpoint sub_item.RefillLevel iff (sub_item.Kind == K_REFILL)
            {
                bins lvl[] = {[0:4]} with (item < (FINAL_DATA_WIDTH == 32 ? 2 : 5));
            }

            Case_cg: coverpoint sub_item.case_key()
            {
                bins c[] = {[0:CASE_KEYS-1]} with (case_ok(item));
            }

            Prio_cg: coverpoint {sub_item.Side, sub_item.ReqI && sub_item.ReqD, sub_item.Second}
            {
                bins single_instr = {3'b000};
                bins single_data  = {3'b100};
                bins data_wins    = {3'b110};
                bins instr_second = {3'b011};
            }

            Lat_cg:  coverpoint sub_item.Lat  { bins lat[]  = {[0:3]}; }
            Hold_cg: coverpoint sub_item.Hold iff (sub_item.Kind != K_REFILL) { bins hold[] = {[0:3]}; }

        endgroup:cvr_grp

        function new (string name = "ptw_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            sub_item.derive();
            cvr_grp.sample();
        endfunction

    endclass:ptw_subscriber

endpackage: ptw_subscriber_pkg
