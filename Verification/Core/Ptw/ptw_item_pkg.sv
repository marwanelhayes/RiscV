// Used by ptw_agent_pkg and ptw_driver_pkg and ptw_interface and ptw_monitor_pkg and ptw_predictor_pkg and ptw_scoreboard_pkg and ptw_seq_pkg and ptw_subscriber_pkg.
package ptw_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    typedef enum {PK_LEAF, PK_LEAF_MIS, PK_PTR, PK_PTR_ADU, PK_INVALID, PK_R0W1,
                  PK_RES_N, PK_RES_PBMT, PK_RES_RSV} pte_kind_e;

    typedef enum {K_REFILL, K_PAGE, K_ACC} walk_kind_e;

    typedef enum {O_REFILL, O_INV, O_R0W1, O_PTR0, O_ADU, O_MIS, O_RES_N, O_RES_PBMT, O_RES_RSV, O_ACC} outcome_e;

    typedef logic [FINAL_DATA_WIDTH-1:0]                    pte_t;
    typedef bit   [MMU_PA_W-MMU_PTE_OFF_W-1:0]              pte_idx_t;
    typedef bit   [MMU_PA_W-1:0]                            pa_t;
    typedef pte_t                                           pte_mem_t [pte_idx_t];
    typedef bit                                             pa_set_t  [pa_t];

    localparam int CASE_KEYS = 4 * 10 * 5 * 2;

    // Checks that a case key names a legal combination of mode, side, level and outcome.
    function automatic bit case_ok (int unsigned key);
        int unsigned side = key % 2;
        int unsigned lvl  = (key / 2) % 5;
        int unsigned oc   = (key / 10) % 10;
        int unsigned mi   = key / 100;
        int unsigned levels = (mi == 0) ? 2 : (mi + 1);
        if (side > 1)
            return 0;
        if ((FINAL_DATA_WIDTH == 32) != (mi == 0))
            return 0;
        if (lvl >= levels)
            return 0;
        if (oc == O_MIS && lvl == 0)
            return 0;
        if (oc == O_PTR0 && lvl != 0)
            return 0;
        if ((oc == O_RES_N || oc == O_RES_PBMT || oc == O_RES_RSV) && FINAL_DATA_WIDTH == 32)
            return 0;
        return 1;
    endfunction: case_ok

    // Used by ptw_agent_pkg and ptw_driver_pkg and ptw_interface and ptw_monitor_pkg and ptw_predictor_pkg and ptw_scoreboard_pkg and ptw_seq_pkg and ptw_subscriber_pkg.
    class ptw_item extends uvm_sequence_item;

        `uvm_object_utils(ptw_item)

        // Constructs the ptw_item object and passes its name to the base class.
        function new (string name = "ptw_item");
            super.new(name);
        endfunction: new

        localparam int RV64 = (FINAL_DATA_WIDTH == 64) ? 1 : 0;

        rand bit ReqI, ReqD;
        rand vm_mode_t SatpMode;
        rand logic [MMU_ASID_W-1:0] SatpAsid;
        rand logic [MMU_PPN_W-1:0] SatpPpn;
        rand vm_mode_t LateMode;
        rand logic [MMU_ASID_W-1:0] LateAsid;
        rand logic [MMU_PPN_W-1:0] LatePpn;
        rand logic [FINAL_DATA_WIDTH-1:0] VAddr [2];
        rand int unsigned EndLvl [2];
        rand pte_kind_e K [2][5];
        rand logic [63:0] Rnd [2][5];
        rand bit Acc [2][5];
        rand int unsigned Lat;
        rand int unsigned Hold;
        rand int unsigned OtherAt;
        rand bit FirstD;
        rand int unsigned ResetAt;
        logic [63:0] Pte [2][5];

        bit Second;
        bit Side;
        walk_kind_e Kind;
        logic [MMU_VPN_W-1:0] RefillVPN;
        logic [MMU_PPN_W-1:0] RefillPPN;
        logic [2:0] RefillLevel;
        logic [6:0] RefillFlags;
        logic [MMU_ASID_W-1:0] RefillAsid;

        outcome_e Outcome;
        int unsigned OutLvl;

        constraint c_mode
        {
            if (RV64)
                SatpMode inside {Sv39, Sv48, Sv57};
            else
                SatpMode == Sv32;
            LateMode inside {Sv32, Sv39, Sv48, Sv57};
            LateMode != SatpMode;
            LateAsid != SatpAsid;
            LatePpn  != SatpPpn;
        }

        constraint c_asid
        {
            SatpAsid dist {0 := 1, [1:255] :/ 2, [256:'1] :/ 2};
        }

        constraint c_req
        {
            {ReqI, ReqD} dist {2'b11 := 3, 2'b10 := 3, 2'b01 := 3};
        }

        constraint c_end
        {
            foreach (EndLvl[s])
            {
                (SatpMode == Sv32) -> EndLvl[s] inside {[0:1]};
                (SatpMode == Sv39) -> EndLvl[s] inside {[0:2]};
                (SatpMode == Sv48) -> EndLvl[s] inside {[0:3]};
                (SatpMode == Sv57) -> EndLvl[s] inside {[0:4]};
            }
        }

        constraint c_kind
        {
            foreach (K[s, l])
            {
                if (l > EndLvl[s])
                    K[s][l] == PK_PTR;
                else if (l == EndLvl[s] && l == 0)
                    K[s][l] dist {PK_LEAF := 6, PK_PTR := 1, PK_PTR_ADU := 1, PK_INVALID := 1, PK_R0W1 := 1,
                                  PK_RES_N := RV64, PK_RES_PBMT := RV64, PK_RES_RSV := RV64};
                else if (l == EndLvl[s])
                    K[s][l] dist {PK_LEAF := 3, PK_LEAF_MIS := 2, PK_PTR_ADU := 1, PK_INVALID := 1, PK_R0W1 := 1,
                                  PK_RES_N := RV64, PK_RES_PBMT := RV64, PK_RES_RSV := RV64};
                else
                    K[s][l] == PK_PTR;
            }
        }

        constraint c_acc
        {
            foreach (Acc[s, l])
                Acc[s][l] dist {0 := 7, 1 := 1};
        }

        constraint c_other
        {
            OtherAt dist {0 := 3, [1:12] :/ 1};
            (ReqI != ReqD) -> OtherAt == 0;
        }

        constraint c_reset
        {
            ResetAt == 0;
        }

        constraint c_timing
        {
            Lat  inside {[0:3]};
            Hold inside {[0:3]};
        }

        // Returns true when the PTE kind is a pointer.
        function bit is_ptr (pte_kind_e k);
            return (k == PK_PTR) || (k == PK_PTR_ADU);
        endfunction: is_ptr

        // Returns the mask of PPN bits that must stay zero for a leaf at level l.
        function logic [63:0] super_mask (int l);
            return (64'd1 << (l * MMU_IDX_W)) - 64'd1;
        endfunction: super_mask

        // Builds a PTE of kind k from the random bits, forcing the bits that kind requires.
        function logic [63:0] make_pte (pte_kind_e k, logic [63:0] r, int l);
            logic [63:0] p = r;
            bit leaf = (k == PK_LEAF) || (k == PK_LEAF_MIS) || (k == PK_RES_N) || (k == PK_RES_PBMT) || (k == PK_RES_RSV);
            p[63:MMU_PPN_W+10] = '0;
            if (leaf)
            begin
                p[0] = 1'b1;
                if (!p[1] && p[2])
                    p[1] = 1'b1;
                if (!p[1] && !p[3])
                    p[3] = 1'b1;
                p[MMU_PPN_W+9:10] = p[MMU_PPN_W+9:10] & ~super_mask(l)[MMU_PPN_W-1:0];
                if (k == PK_LEAF_MIS)
                    p[10 + (r[63:56] % (l * MMU_IDX_W))] = 1'b1;
                if (k == PK_RES_N)
                    p[63] = 1'b1;
                if (k == PK_RES_PBMT)
                begin
                    p[62:61] = r[62:61];
                    if (p[62:61] == 2'b00)
                        p[61] = 1'b1;
                end
                if (k == PK_RES_RSV)
                begin
                    p[60:54] = r[60:54];
                    if (p[60:54] == 7'b0)
                        p[54] = 1'b1;
                end
            end
            else if (is_ptr(k))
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
            else if (k == PK_INVALID)
                p[0] = 1'b0;
            else
            begin
                p[0] = 1'b1;
                p[1] = 1'b0;
                p[2] = 1'b1;
            end
            if (!RV64)
                p[63:32] = '0;
            return p;
        endfunction: make_pte

        // Returns the VPN field for level l of the address of side s.
        function logic [MMU_IDX_W-1:0] vpn_seg (int s, int l);
            logic [MMU_VPN_W-1:0] vpn = VAddr[s][MMU_VPN_W+11:12];
            return MMU_IDX_W'(vpn >> (l * MMU_IDX_W));
        endfunction: vpn_seg

        // Keeps the two sides' tables and root from aliasing after randomization.
        function void post_randomize ();
            int levels = vm_levels(SatpMode);
            int bits   = vm_va_bits(SatpMode);
            bit [MMU_PPN_W-1:0] used [$];
            logic [MMU_PPN_W-1:0] ppn;

            if (vpn_seg(0, levels - 1) == vpn_seg(1, levels - 1))
                VAddr[1][bits - MMU_IDX_W] = !VAddr[1][bits - MMU_IDX_W];
            for (int s = 0; s < 2; s++)
            begin
                for (int i = bits; i < FINAL_DATA_WIDTH; i++)
                begin
                    VAddr[s][i] = VAddr[s][bits - 1];
                end
            end

            used.push_back(SatpPpn);
            for (int s = 0; s < 2; s++)
            begin
                for (int l = levels - 1; l >= 0; l--)
                begin
                    Pte[s][l] = make_pte(K[s][l], Rnd[s][l], l);
                end
                for (int l = levels - 1; l > 0; l--)
                begin
                    if (Acc[s][l] || K[s][l] != PK_PTR)
                        break;
                    ppn = Pte[s][l][MMU_PPN_W+9:10];
                    while (ppn inside {used})
                        ppn = ppn + 1'b1;
                    used.push_back(ppn);
                    Pte[s][l][MMU_PPN_W+9:10] = ppn;
                end
            end
        endfunction: post_randomize

        // Returns true when side s has a request.
        function bit requested (int s);
            return (s == 0) ? ReqI : ReqD;
        endfunction: requested

        // Builds the memory image of the requested walks as PTE and fault maps.
        function void fill_image (ref pte_mem_t mem, ref pa_set_t fault);
            pa_t addr;
            logic [MMU_PPN_W-1:0] base;
            mem.delete();
            fault.delete();
            for (int s = 0; s < 2; s++)
            begin
                if (requested(s))
                begin
                    base = SatpPpn;
                    for (int l = vm_levels(SatpMode) - 1; l >= 0; l--)
                    begin
                        addr = {base, vpn_seg(s, l), MMU_PTE_OFF_W'(0)};
                        mem[addr >> MMU_PTE_OFF_W] = Pte[s][l][FINAL_DATA_WIDTH-1:0];
                        if (Acc[s][l])
                            fault[addr] = 1'b1;
                        if (Acc[s][l] || K[s][l] != PK_PTR || l == 0)
                            break;
                        base = Pte[s][l][MMU_PPN_W+9:10];
                    end
                end
            end
        endfunction: fill_image

        // Derives the outcome and end level of the walk on the item side from the PTE kinds.
        function void derive ();
            int s = Side;
            Outcome = O_REFILL;
            OutLvl  = 0;
            for (int l = vm_levels(SatpMode) - 1; l >= 0; l--)
            begin
                OutLvl = l;
                if (Acc[s][l])
                begin
                    Outcome = O_ACC;
                    return;
                end
                // Maps the PTE kind at each level to the walk outcome.
                case (K[s][l])
                    PK_INVALID:  Outcome = O_INV;
                    PK_R0W1:     Outcome = O_R0W1;
                    PK_PTR_ADU:  Outcome = O_ADU;
                    PK_LEAF_MIS: Outcome = O_MIS;
                    PK_RES_N:    Outcome = O_RES_N;
                    PK_RES_PBMT: Outcome = O_RES_PBMT;
                    PK_RES_RSV:  Outcome = O_RES_RSV;
                    PK_LEAF:     Outcome = O_REFILL;
                    default:
                    begin
                        if (l == 0)
                            Outcome = O_PTR0;
                        else
                            continue;
                    end
                endcase
                return;
            end
        endfunction: derive

        // Returns the case key that identifies the mode, outcome, level and side of the walk.
        function int unsigned case_key ();
            int unsigned mi = (SatpMode == Sv32) ? 0 : (SatpMode == Sv39) ? 1 : (SatpMode == Sv48) ? 2 : 3;
            return (((mi * 10 + int'(Outcome)) * 5 + OutLvl) * 2) + int'(Side);
        endfunction: case_key

        // Formats the item fields as text.
        virtual function string convert2str();
            return $sformatf("ReqI=%0d ReqD=%0d Mode=%s Asid=%0h Satp=%0h VAI=%0h VAD=%0h EndLvl=%0d/%0d Lat=%0d Hold=%0d OtherAt=%0d FirstD=%0d ResetAt=%0d | Second=%0d Side=%0d Kind=%s VPN=%0h PPN=%0h Level=%0d Flags=%0h RAsid=%0h",
                ReqI, ReqD, SatpMode.name(), SatpAsid, SatpPpn, VAddr[0], VAddr[1], EndLvl[0], EndLvl[1], Lat, Hold, OtherAt, FirstD, ResetAt,
                Second, Side, Kind.name(), RefillVPN, RefillPPN, RefillLevel, RefillFlags, RefillAsid);
        endfunction: convert2str

        // Compares the item fields with another item and returns true when they match.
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
                        && (this.RefillLevel === other.RefillLevel)
                        && (this.RefillFlags === other.RefillFlags)
                        && (this.RefillAsid  === other.RefillAsid);
            return ok;
        endfunction:do_compare

        // Copies all item fields from another item.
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
            this.SatpMode    = other.SatpMode;
            this.SatpAsid    = other.SatpAsid;
            this.SatpPpn     = other.SatpPpn;
            this.LateMode    = other.LateMode;
            this.LateAsid    = other.LateAsid;
            this.LatePpn     = other.LatePpn;
            this.VAddr       = other.VAddr;
            this.EndLvl      = other.EndLvl;
            this.K           = other.K;
            this.Rnd         = other.Rnd;
            this.Acc         = other.Acc;
            this.Lat         = other.Lat;
            this.Hold        = other.Hold;
            this.OtherAt     = other.OtherAt;
            this.FirstD      = other.FirstD;
            this.ResetAt     = other.ResetAt;
            this.Pte         = other.Pte;
            this.Second      = other.Second;
            this.Side        = other.Side;
            this.Kind        = other.Kind;
            this.RefillVPN   = other.RefillVPN;
            this.RefillPPN   = other.RefillPPN;
            this.RefillLevel = other.RefillLevel;
            this.RefillFlags = other.RefillFlags;
            this.RefillAsid  = other.RefillAsid;
            this.Outcome     = other.Outcome;
            this.OutLvl      = other.OutLvl;
        endfunction:do_copy

    endclass: ptw_item

endpackage: ptw_item_pkg
