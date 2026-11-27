// =============================================================================
// ptw_item_pkg.sv
// -----------------------------------------------------------------------------
// PTW sequence item: one walk scenario (a page-table image for the instruction
// side and one for the data side, which of them request, PTE-read fault
// injection, response latency) plus the observed result of one completed walk.
//
// Stimulus side index: [0] = instruction (ITLB), [1] = data (DTLB).
// The image holds a root PTE and, when the root PTE is a pointer, a leaf-table
// PTE. A PTE is built from a kind so every fault rule of the Sv32 translation
// process is hit often. Page-table addresses of the two sides never collide.
// =============================================================================
package ptw_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    typedef enum {PK_LEAF, PK_LEAF_MIS, PK_PTR, PK_PTR_ADU, PK_INVALID, PK_R0W1} pte_kind_e;

    typedef enum {K_REFILL, K_PAGE, K_ACC} walk_kind_e;

    // Why the walk ends, derived from the kinds the image was built from
    typedef enum {R_LEAF4K, R_MEGA, R_INV1, R_INV0, R_R0W1_1, R_R0W1_0, R_PTR0, R_ADU1, R_ADU0,
                  R_MIS, R_ACC1, R_ACC0} reason_e;

    class ptw_item extends uvm_sequence_item;

        `uvm_object_utils(ptw_item)

        function new (string name = "ptw_item");
            super.new(name);
        endfunction: new

        // ── Stimulus ─────────────────────────────────────────────────────────
        rand bit ReqI, ReqD;
        rand logic [31:0] VAddr [2];
        rand logic [21:0] SatpPpn;
        rand pte_kind_e K1 [2];             // root PTE kind
        rand pte_kind_e K0 [2];             // leaf-table PTE kind
        rand logic [31:0] Rnd1 [2];         // random bits the PTEs are built from
        rand logic [31:0] Rnd0 [2];
        rand bit Acc1 [2];                  // PTE read at the root level fails PMA/PMP
        rand bit Acc0 [2];                  // PTE read at the leaf level fails PMA/PMP
        rand int unsigned Lat;              // maximum PTE read latency
        rand int unsigned Hold;             // cycles a walk fault is held before it is cleared
        logic [31:0] Pte1 [2];
        logic [31:0] Pte0 [2];

        // ── Observed result of one completed walk ────────────────────────────
        bit Second;                         // second walk of an item with both sides requesting
        bit Side;                           // walk served side: 0 instruction, 1 data
        walk_kind_e Kind;
        logic [19:0] RefillVPN;
        logic [21:0] RefillPPN;
        bit RefillMega;
        logic [5:0] RefillFlags;

        constraint c_req
        {
            {ReqI, ReqD} dist {2'b11 := 3, 2'b10 := 3, 2'b01 := 3};
            VAddr[0][31:22] != VAddr[1][31:22];
        }

        constraint c_kind
        {
            foreach (K1[s])
                K1[s] dist {PK_LEAF := 2, PK_LEAF_MIS := 1, PK_PTR := 6, PK_PTR_ADU := 1, PK_INVALID := 1, PK_R0W1 := 1};
            foreach (K0[s])
                K0[s] dist {PK_LEAF := 5, PK_PTR := 1, PK_PTR_ADU := 1, PK_INVALID := 1, PK_R0W1 := 1};
        }

        constraint c_acc
        {
            foreach (Acc1[s])
                Acc1[s] dist {0 := 9, 1 := 1};
            foreach (Acc0[s])
                Acc0[s] dist {0 := 7, 1 := 1};
        }

        constraint c_timing
        {
            Lat  inside {[0:3]};
            Hold inside {[0:3]};
        }

        function bit is_ptr (pte_kind_e k);
            return (k == PK_PTR) || (k == PK_PTR_ADU);
        endfunction: is_ptr

        function logic [31:0] make_pte (pte_kind_e k, logic [31:0] r, bit root);
            logic [31:0] p = r;
            case (k)
                PK_LEAF, PK_LEAF_MIS:
                begin
                    p[0] = 1'b1;
                    if (!p[1] && p[2])
                        p[1] = 1'b1;
                    if (!p[1] && !p[3])
                        p[3] = 1'b1;
                    if (root && k == PK_LEAF)
                        p[19:10] = '0;
                    if (root && k == PK_LEAF_MIS && p[19:10] == '0)
                        p[10] = 1'b1;
                end
                PK_PTR, PK_PTR_ADU:
                begin
                    p[3:0] = 4'b0001;
                    p[7:6] = '0;
                    p[4]   = 1'b0;
                    if (k == PK_PTR_ADU)
                    begin
                        p[7:6] = r[9:8];
                        p[4]   = r[11];
                        if (p[7:6] == 2'b00 && !p[4])
                            p[6] = 1'b1;
                    end
                end
                PK_INVALID: p[0] = 1'b0;
                PK_R0W1:
                begin
                    p[0] = 1'b1;
                    p[1] = 1'b0;
                    p[2] = 1'b1;
                end
            endcase
            return p;
        endfunction: make_pte

        // Pointer targets must not alias a table of the other side or the root
        function void post_randomize ();
            foreach (Pte1[s])
            begin
                Pte1[s] = make_pte(K1[s], Rnd1[s], 1'b1);
                Pte0[s] = make_pte(K0[s], Rnd0[s], 1'b0);
            end
            foreach (Pte1[s])
            begin
                while (is_ptr(K1[s]) && (Pte1[s][31:10] == SatpPpn || (s == 1 && is_ptr(K1[0]) && Pte1[1][31:10] == Pte1[0][31:10])))
                    Pte1[s][31:10] = Pte1[s][31:10] + 1'b1;
            end
        endfunction: post_randomize

        function bit requested (int s);
            return (s == 0) ? ReqI : ReqD;
        endfunction: requested

        // Memory image (word address -> PTE) and PTE byte addresses whose read faults
        function void fill_image (ref logic [31:0] mem [bit [31:0]], ref bit fault [bit [33:0]]);
            logic [31:0] a1, a0;
            mem.delete();
            fault.delete();
            for (int s = 0; s < 2; s++)
            begin
                if (requested(s))
                begin
                    a1 = {SatpPpn, VAddr[s][31:22]};
                    mem[a1] = Pte1[s];
                    if (Acc1[s])
                        fault[{a1, 2'b00}] = 1'b1;
                    if (is_ptr(K1[s]))
                    begin
                        a0 = {Pte1[s][31:10], VAddr[s][21:12]};
                        mem[a0] = Pte0[s];
                        if (Acc0[s])
                            fault[{a0, 2'b00}] = 1'b1;
                    end
                end
            end
        endfunction: fill_image

        function reason_e reason (int s);
            if (Acc1[s])
                return R_ACC1;
            case (K1[s])
                PK_INVALID:  return R_INV1;
                PK_R0W1:     return R_R0W1_1;
                PK_PTR_ADU:  return R_ADU1;
                PK_LEAF:     return R_MEGA;
                PK_LEAF_MIS: return R_MIS;
                default:
                begin
                    if (Acc0[s])
                        return R_ACC0;
                    case (K0[s])
                        PK_INVALID: return R_INV0;
                        PK_R0W1:    return R_R0W1_0;
                        PK_PTR:     return R_PTR0;
                        PK_PTR_ADU: return R_ADU0;
                        default:    return R_LEAF4K;
                    endcase
                end
            endcase
        endfunction: reason

        virtual function string convert2str();
            return $sformatf("ReqI=%0d ReqD=%0d VAI=%0h VAD=%0h Satp=%0h Pte1=%0h/%0h Pte0=%0h/%0h Acc1=%0d/%0d Acc0=%0d/%0d Lat=%0d Hold=%0d | Second=%0d Side=%0d Kind=%s VPN=%0h PPN=%0h Mega=%0d Flags=%0h",
                ReqI, ReqD, VAddr[0], VAddr[1], SatpPpn, Pte1[0], Pte1[1], Pte0[0], Pte0[1], Acc1[0], Acc1[1], Acc0[0], Acc0[1], Lat, Hold,
                Second, Side, Kind.name(), RefillVPN, RefillPPN, RefillMega, RefillFlags);
        endfunction: convert2str

        // The completed walk: served side, outcome and, for a refill, the entry
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            ptw_item other;
            bit ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a ptw_item")
                return 1'b0;
            end

            ok = super.do_compare(rhs, comparer)
                && (this.Side === other.Side)
                && (this.Kind === other.Kind);
            if (this.Kind == K_REFILL && other.Kind == K_REFILL)
                ok = ok && (this.RefillVPN   === other.RefillVPN)
                        && (this.RefillPPN   === other.RefillPPN)
                        && (this.RefillMega  === other.RefillMega)
                        && (this.RefillFlags === other.RefillFlags);
            return ok;
        endfunction:do_compare

        virtual function void do_copy (uvm_object rhs);
            ptw_item other;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a ptw_item")
                return;
            end

            super.do_copy(rhs);
            this.ReqI        = other.ReqI;
            this.ReqD        = other.ReqD;
            this.VAddr       = other.VAddr;
            this.SatpPpn     = other.SatpPpn;
            this.K1          = other.K1;
            this.K0          = other.K0;
            this.Rnd1        = other.Rnd1;
            this.Rnd0        = other.Rnd0;
            this.Acc1        = other.Acc1;
            this.Acc0        = other.Acc0;
            this.Lat         = other.Lat;
            this.Hold        = other.Hold;
            this.Pte1        = other.Pte1;
            this.Pte0        = other.Pte0;
            this.Second      = other.Second;
            this.Side        = other.Side;
            this.Kind        = other.Kind;
            this.RefillVPN   = other.RefillVPN;
            this.RefillPPN   = other.RefillPPN;
            this.RefillMega  = other.RefillMega;
            this.RefillFlags = other.RefillFlags;
        endfunction:do_copy

    endclass: ptw_item

endpackage: ptw_item_pkg
