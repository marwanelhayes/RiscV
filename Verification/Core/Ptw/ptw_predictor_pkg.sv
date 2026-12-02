// =============================================================================
// ptw_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model for the PTW: a software multi-level walk (Sv32 / Sv39 / Sv48 / Sv57) written from the
// privileged spec "Virtual Address Translation Process" (steps 2-7) with vm_ref_pkg::pte_eval, run on the
// page-table image of each completed walk.
//
// The served side is predicted too: when both TLBs request, the data side is
// walked first and the instruction side second.
// =============================================================================
package ptw_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import vm_ref_pkg::*;
    import ptw_item_pkg::*;

    class ptw_predictor extends base_predictor #(ptw_item);

        `uvm_component_utils(ptw_predictor)

        function new (string name = "ptw_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        pte_mem_t mem;
        pa_set_t fault;

        // Walk side s of t, one PTE per level from vm_levels(mode) - 1 down (Priv §12.3.2); fills Kind
        // and the refill fields of exp. The structural PTE rules are vm_ref_pkg::pte_eval.
        function void walk (ptw_item t, ptw_item exp, int s);
            logic [MMU_PPN_W-1:0] ppn = t.SatpPpn;
            logic [MMU_VPN_W-1:0] vpn = t.VAddr[s][MMU_VPN_W+11:12];
            pa_t addr;
            logic [63:0] pte;

            for (int i = vm_levels(t.SatpMode) - 1; i >= 0; i--)
            begin
                addr = {ppn, MMU_IDX_W'(vpn >> (i * MMU_IDX_W)), MMU_PTE_OFF_W'(0)};
                if (fault.exists(addr))
                begin
                    exp.Kind = K_ACC;
                    return;
                end
                pte = 64'(mem[addr >> MMU_PTE_OFF_W]);
                case (pte_eval(pte, i))
                    PTE_PAGE_FAULT:
                    begin
                        exp.Kind = K_PAGE;
                        return;
                    end
                    PTE_LEAF:
                    begin
                        exp.Kind        = K_REFILL;
                        exp.RefillVPN   = vpn;
                        exp.RefillPPN   = pte[MMU_PPN_W+9:10];
                        exp.RefillLevel = 3'(i);
                        exp.RefillFlags = {pte[5], pte[7], pte[6], pte[4], pte[3], pte[2], pte[1]};
                        exp.RefillAsid  = t.SatpAsid;
                        return;
                    end
                    default: ppn = pte[MMU_PPN_W+9:10];
                endcase
            end
        endfunction:walk

        virtual function void write (ptw_item t);
            ptw_item exp;
            exp = ptw_item::type_id::create("exp");
            exp.copy(t);
            if (t.ReqI && t.ReqD)
                exp.Side = !t.Second;
            else
                exp.Side = t.ReqD;
            t.fill_image(mem, fault);
            walk(t, exp, exp.Side);
            exp_port.write(exp);
        endfunction:write

    endclass:ptw_predictor

endpackage:ptw_predictor_pkg
