// Used by ptw_env_pkg.
package ptw_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import vm_ref_pkg::*;
    import ptw_item_pkg::*;

    // Used by ptw_env_pkg.
    class ptw_predictor extends base_predictor #(ptw_item);

        `uvm_component_utils(ptw_predictor)

        // Constructs the ptw_predictor object and passes its name and parent to the base class.
        function new (string name = "ptw_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        pte_mem_t mem;
        pa_set_t fault;

        // Walks side s of the item one PTE per level from the top level down, filling the expected outcome.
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
                // Maps the PTE evaluation result to the expected walk outcome.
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

        // Computes the expected walk result for one observed item and sends it to the scoreboard.
        virtual function void write (ptw_item t);
            ptw_item exp;
            exp = ptw_item::type_id::create("exp");
            exp.copy(t);
            if (t.ReqI && t.ReqD)
                exp.Side = (t.OtherAt == 0 || t.FirstD) ? !t.Second : t.Second;
            else
                exp.Side = t.ReqD;
            t.fill_image(mem, fault);
            walk(t, exp, exp.Side);
            exp_port.write(exp);
        endfunction:write

    endclass:ptw_predictor

endpackage:ptw_predictor_pkg
