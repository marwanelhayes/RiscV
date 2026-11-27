// =============================================================================
// ptw_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model for the PTW: a software two-level Sv32 walk written from the
// privileged spec "Virtual Address Translation Process" (steps 2-5), run on the
// page-table image of each completed walk.
//
// The served side is predicted too: when both TLBs request, the data side is
// walked first and the instruction side second.
// =============================================================================
package ptw_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import ptw_item_pkg::*;

    class ptw_predictor extends base_predictor #(ptw_item);

        `uvm_component_utils(ptw_predictor)

        function new (string name = "ptw_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        logic [31:0] mem [bit [31:0]];
        bit fault [bit [33:0]];

        // Walk side s of t; fills Kind and the refill fields of exp
        function void walk (ptw_item t, ptw_item exp, int s);
            logic [21:0] ppn = t.SatpPpn;
            logic [33:0] addr;
            logic [31:0] pte;

            for (int i = 1; i >= 0; i--)
            begin
                addr = {ppn, (i == 1) ? t.VAddr[s][31:22] : t.VAddr[s][21:12], 2'b00};
                if (fault.exists(addr))
                begin
                    exp.Kind = K_ACC;
                    return;
                end
                pte = mem[addr[33:2]];
                exp.Kind = K_PAGE;
                if (!pte[0] || (!pte[1] && pte[2]))
                    return;
                if (pte[1] || pte[3])
                begin
                    if (i > 0 && pte[19:10] != 0)
                        return;
                    exp.Kind        = K_REFILL;
                    exp.RefillVPN   = t.VAddr[s][31:12];
                    exp.RefillPPN   = pte[31:10];
                    exp.RefillMega  = (i > 0);
                    exp.RefillFlags = {pte[7], pte[6], pte[4], pte[3], pte[2], pte[1]};
                    return;
                end
                if (i == 0 || pte[7] || pte[6] || pte[4])
                    return;
                ppn = pte[31:10];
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
