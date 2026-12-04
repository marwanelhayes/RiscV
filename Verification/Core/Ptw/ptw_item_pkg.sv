// =============================================================================
// ptw_item_pkg.sv
// -----------------------------------------------------------------------------
// PTW sequence item: one walk scenario (a page-table image for the instruction
// side and one for the data side, which of them request, satp mode / ASID, PTE
// read fault injection, response latency) plus the observed result of one
// completed walk.
//
// Stimulus side index: [0] = instruction (ITLB), [1] = data (DTLB).
// Each side has one PTE per table level (index = level, 0 = leaf table). The
// level a walk is meant to end at (EndLvl) is chosen first: every level above
// it is a pointer, the end level gets any kind, so every mode x level x outcome
// is hit often. A PTE is built from a kind, so every structural rule of Priv
// §12.3.2 and the §12.4.1 reserved/N/PBMT bits are hit. RV32 walks Sv32 only,
// RV64 walks Sv39 / Sv48 / Sv57 with 64-bit PTEs. Page tables never collide.
// =============================================================================
package ptw_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    typedef enum {PK_LEAF, PK_LEAF_MIS, PK_PTR, PK_PTR_ADU, PK_INVALID, PK_R0W1,
                  PK_RES_N, PK_RES_PBMT, PK_RES_RSV} pte_kind_e;

    typedef enum {K_REFILL, K_PAGE, K_ACC} walk_kind_e;

    // Why the walk ends, derived from the kinds the image was built from
    typedef enum {O_REFILL, O_INV, O_R0W1, O_PTR0, O_ADU, O_MIS, O_RES_N, O_RES_PBMT, O_RES_RSV, O_ACC} outcome_e;

    typedef logic [FINAL_DATA_WIDTH-1:0]                    pte_t;
    typedef bit   [MMU_PA_W-MMU_PTE_OFF_W-1:0]              pte_idx_t;
    typedef bit   [MMU_PA_W-1:0]                            pa_t;
    typedef pte_t                                           pte_mem_t [pte_idx_t];
    typedef bit                                             pa_set_t  [pa_t];

    // One case of the coverage: {mode, outcome, level, side}; mode index 0..3 = Sv32, Sv39, Sv48, Sv57
    localparam int CASE_KEYS = 4 * 10 * 5 * 2;

    function automatic bit case_ok (int unsigned key);
        int unsigned side   = key % 2;
        int unsigned lvl    = (key / 2) % 5;
        int unsigned oc     = (key / 10) % 10;
        int unsigned mi     = key / 100;
        int unsigned levels = (mi == 0) ? 2 : (mi + 1);
        if (side > 1)
            return 0;
        if ((FINAL_DATA_WIDTH == 32) != (mi == 0))
            return 0;                                           // Sv32 only on RV32, Sv39/48/57 only on RV64
        if (lvl >= levels)
            return 0;
        if (oc == O_MIS && lvl == 0)
            return 0;                                           // a 4 KiB leaf cannot be misaligned
        if (oc == O_PTR0 && lvl != 0)
            return 0;                                           // pointer-at-level-0 is a level 0 event
        if ((oc == O_RES_N || oc == O_RES_PBMT || oc == O_RES_RSV) && FINAL_DATA_WIDTH == 32)
            return 0;                                           // no N/PBMT/reserved bits in a 32-bit PTE
        return 1;
    endfunction: case_ok

    class ptw_item extends uvm_sequence_item;

        `uvm_object_utils(ptw_item)

        function new (string name = "ptw_item");
            super.new(name);
        endfunction: new

        localparam int RV64 = (FINAL_DATA_WIDTH == 64) ? 1 : 0;

        // ── Stimulus ─────────────────────────────────────────────────────────
        rand bit ReqI, ReqD;
        rand vm_mode_t SatpMode;
        rand logic [MMU_ASID_W-1:0] SatpAsid;
        rand logic [MMU_PPN_W-1:0] SatpPpn;
        rand vm_mode_t LateMode;                // satp seen by the walker after the walk has started (single request only)
        rand logic [MMU_ASID_W-1:0] LateAsid;
        rand logic [MMU_PPN_W-1:0] LatePpn;
        rand logic [FINAL_DATA_WIDTH-1:0] VAddr [2];
        rand int unsigned EndLvl [2];           // level the walk is meant to end at
        rand pte_kind_e K [2][5];               // PTE kind per level
        rand logic [63:0] Rnd [2][5];           // random bits the PTEs are built from
        rand bit Acc [2][5];                    // PTE read at this level fails PMA/PMP
        rand int unsigned Lat;                  // maximum PTE read latency
        rand int unsigned Hold;                 // cycles a walk fault is held before it is cleared
        logic [63:0] Pte [2][5];

        // ── Observed result of one completed walk ────────────────────────────
        bit Second;                             // second walk of an item with both sides requesting
        bit Side;                               // walk served side: 0 instruction, 1 data
        walk_kind_e Kind;
        logic [MMU_VPN_W-1:0]  RefillVPN;
        logic [MMU_PPN_W-1:0]  RefillPPN;
        logic [2:0]            RefillLevel;
        logic [6:0]            RefillFlags;
        logic [MMU_ASID_W-1:0] RefillAsid;

        // ── Derived from the stimulus by derive() for the served side ────────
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

        constraint c_timing
        {
            Lat  inside {[0:3]};
            Hold inside {[0:3]};
        }

        function bit is_ptr (pte_kind_e k);
            return (k == PK_PTR) || (k == PK_PTR_ADU);
        endfunction: is_ptr

        // Mask of the low PPN bits that a leaf at this level must keep zero
        function logic [63:0] super_mask (int l);
            return (64'd1 << (l * MMU_IDX_W)) - 64'd1;
        endfunction: super_mask

        function logic [63:0] make_pte (pte_kind_e k, logic [63:0] r, int l);
            logic [63:0] p    = r;
            bit          leaf = (k == PK_LEAF) || (k == PK_LEAF_MIS) || (k == PK_RES_N) || (k == PK_RES_PBMT) || (k == PK_RES_RSV);
            // N, PBMT and reserved bits (bit 63:54) are zero unless the kind sets them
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

        // VPN[l] of the address of side s
        function logic [MMU_IDX_W-1:0] vpn_seg (int s, int l);
            logic [MMU_VPN_W-1:0] vpn = VAddr[s][MMU_VPN_W+11:12];
            return MMU_IDX_W'(vpn >> (l * MMU_IDX_W));
        endfunction: vpn_seg

        // The side's tables must not alias one another or the root: the walks start at the same
        // root, so the top-level index differs, and every pointer gets a table of its own.
        function void post_randomize ();
            int                   levels = vm_levels(SatpMode);
            int                   bits   = vm_va_bits(SatpMode);
            bit   [MMU_PPN_W-1:0] used   [$];
            logic [MMU_PPN_W-1:0] ppn;

            if (vpn_seg(0, levels - 1) == vpn_seg(1, levels - 1))
                VAddr[1][bits - MMU_IDX_W] = !VAddr[1][bits - MMU_IDX_W];
            // Canonical addresses: bits above the mode's VA width copy its top bit (Priv §12.4)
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

        function bit requested (int s);
            return (s == 0) ? ReqI : ReqD;
        endfunction: requested

        // Memory image (PTE index -> PTE) and PTE byte addresses whose read faults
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

        // Outcome and level the walk of side s ends at, from the kinds the image was built from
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

        function int unsigned case_key ();
            int unsigned mi = (SatpMode == Sv32) ? 0 : (SatpMode == Sv39) ? 1 : (SatpMode == Sv48) ? 2 : 3;
            return (((mi * 10 + int'(Outcome)) * 5 + OutLvl) * 2) + int'(Side);
        endfunction: case_key

        virtual function string convert2str();
            return $sformatf("ReqI=%0d ReqD=%0d Mode=%s Asid=%0h Satp=%0h VAI=%0h VAD=%0h EndLvl=%0d/%0d Lat=%0d Hold=%0d | Second=%0d Side=%0d Kind=%s VPN=%0h PPN=%0h Level=%0d Flags=%0h RAsid=%0h",
                ReqI, ReqD, SatpMode.name(), SatpAsid, SatpPpn, VAddr[0], VAddr[1], EndLvl[0], EndLvl[1], Lat, Hold,
                Second, Side, Kind.name(), RefillVPN, RefillPPN, RefillLevel, RefillFlags, RefillAsid);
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
                        && (this.RefillLevel === other.RefillLevel)
                        && (this.RefillFlags === other.RefillFlags)
                        && (this.RefillAsid  === other.RefillAsid);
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
