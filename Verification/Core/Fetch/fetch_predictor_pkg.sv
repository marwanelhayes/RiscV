// =============================================================================
// fetch_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model (predictor) for the fetch stage.
//
// Implements the emit-before-update sequential reference model so its output
// transaction is sampled in lockstep with the registered DUT IF/ID outputs.
//
// Flow:
//   1. Listen on the monitor analysis port (subscriber pattern).
//   2. Publish the previous-cycle register contents on exp_port (this matches
//      what the monitor sampled this cycle from the DUT).
//   3. Advance the internal shadow register from the current inputs gated by
//      CacheHitF (cache refill freezes IF/ID just like the design).
//
// The instruction memory image is loaded from the program directory
// (tb_base_pkg::program_file), the same file the TB instruction memory loads.
//
// Translation (cards B5.3, B5.4): an ITLB model (8 entries, round robin, a flush
// drops a coincident refill) is filled from the walker's refill inputs. Entries carry
// page level, ASID and G; a hit needs G or an equal ASID and a VPN match below the
// entry's level; superpages keep the low VPN bits in the PA (Priv §12.3.2 step 10).
// SFENCE.VMA flushes per Priv §12.2.1: the VA part and the ASID part must both select
// an entry, an ASID flush never removes a G entry. On RV64 a non-canonical PC
// (bits 63:va_bits-1 not all equal, Priv §12.4) is a page fault that beats every other
// check and never asks for a walk. ITLBMissF, the physical fetch address and the page
// fault (vm_ref_pkg::pte_check) are exact. A held walk fault (FaultI) beats the TLB,
// and a page fault beats the PMP/RAM check of the physical address.
// =============================================================================
package fetch_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import riscv_iss_pkg::riscv_iss;
    import vm_ref_pkg::*;
    import fetch_item_pkg::*;

    localparam int ITLB_ENTRIES = 8;        // matches the ITLB's ENTRIES

    typedef struct
    {
        bit [2:0]            level;
        bit                  is_global;
        bit [MMU_ASID_W-1:0] asid;
        bit [MMU_VPN_W-1:0]  vpn;
        bit [MMU_PPN_W-1:0]  ppn;
        bit [5:0]            flags;         // {D, A, U, X, W, R}
    } page_t;

    class fetch_predictor extends base_predictor #(fetch_item);

        `uvm_component_utils(fetch_predictor)

        riscv_iss pmp_ref = new();

        function new (string name = "fetch_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        fetch_item shadow_inputs,exp_clone ,exp;

        // Reference memory image (binary1.txt of the program directory)
        // One entry per 32-bit instruction (the image format), at any XLEN
        localparam int DEPTH = (2**(FINAL_ADDR_WIDTH-2));
        localparam logic [INSTR_WIDTH-1:0] NOP = 32'h00_00_00_13;   // ADDI x0, x0, 0
        logic [INSTR_WIDTH-1:0] memory [DEPTH];

        // Shadow IF/ID register (advanced one cycle behind the emit)
        logic [FINAL_DATA_WIDTH-1:0] q_PCPlus4D;
        logic [INSTR_WIDTH-1:0]      q_InstructionD;
        logic                        q_ValidD;
        logic                        q_FetchExcD;     // instruction page or access fault
        exc_cause_t                  q_FetchExcCauseD;

        // ITLB model
        page_t itlb [ITLB_ENTRIES];
        bit    itlb_valid [ITLB_ENTRIES];
        int    itlb_ptr;

        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp = fetch_item::type_id::create("exp");
            foreach (memory[i]) memory[i] = '0;
            $readmemb(program_file("binary1.txt"), memory);
            q_PCPlus4D     = '0;
            q_InstructionD = NOP;
            q_ValidD       = 1'b0;
            q_FetchExcD    = 1'b0;
            q_FetchExcCauseD = InstrAccessFault;
            itlb_clear();
        endfunction:build_phase

        function void itlb_clear ();
            foreach (itlb_valid[i])
                itlb_valid[i] = 0;
            itlb_ptr = 0;
        endfunction:itlb_clear

        // Low level*MMU_IDX_W VPN bits: the part a superpage passes through
        function bit [MMU_VPN_W-1:0] low_bits (bit [2:0] level);
            bit [MMU_VPN_W-1:0] m;
            m = '0;
            for (int b = 0; b < int'(level) * MMU_IDX_W; b++)
                m[b] = 1'b1;
            return m;
        endfunction:low_bits

        function bit vpn_covers (page_t p, bit [MMU_VPN_W-1:0] v);
            return ((p.vpn ^ v) & ~low_bits(p.level)) == '0;
        endfunction:vpn_covers

        // Lowest matching entry (refills follow misses, so at most one matches)
        function bit itlb_lookup (fetch_item t, output page_t p);
            foreach (itlb[i])
            begin
                if (itlb_valid[i] && (itlb[i].is_global || itlb[i].asid == t.SatpAsid) &&
                    vpn_covers(itlb[i], t.PCF[MMU_VPN_W+11:12]))
                begin
                    p = itlb[i];
                    return 1;
                end
            end
            return 0;
        endfunction:itlb_lookup

        // Priv §12.4: VA[63:va_bits-1] must all equal bit va_bits-1; only RV64 can break it
        function bit non_canonical (fetch_item t);
            int top;
            if (FINAL_DATA_WIDTH == 32 || t.SatpMode == Bare)
                return 0;
            top = vm_va_bits(t.SatpMode) - 1;
            for (int b = top + 1; b < FINAL_DATA_WIDTH; b++)
                if (t.PCF[b] != t.PCF[top])
                    return 1;
            return 0;
        endfunction:non_canonical

        // Priv §12.2.1: the entry is removed when both the VA and the ASID part select it
        function void itlb_flush (fetch_item t);
            foreach (itlb[i])
                if (itlb_valid[i] && (t.TLBFlushAnyVA || vpn_covers(itlb[i], t.TLBFlushVPN)) &&
                    (t.TLBFlushAnyAsid || (!itlb[i].is_global && itlb[i].asid == t.TLBFlushAsid)))
                    itlb_valid[i] = 0;
        endfunction:itlb_flush

        // On the full core the program can change. Capture the instruction
        // AXI refill beats so a cached copy stays usable until its next refill.
        virtual task run_phase(uvm_phase phase);
            virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH, CACHE_AXI_SIZE) bus;
            logic [FINAL_ADDR_WIDTH-1:0] addr;
            if(!uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
                    CACHE_AXI_SIZE))::get(this, "", "I_AXI", bus)) return;
            forever begin
                @(posedge bus.clk);
                if(bus.MARValid && bus.MARReady)
                    addr = bus.MARAddr;
                if(bus.MRRValid && bus.MRReady) begin
                    for(int i = 0; i < FINAL_DATA_WIDTH/INSTR_WIDTH; i++)
                        memory[(addr >> 2) + i] = bus.MRRData[i*INSTR_WIDTH +: INSTR_WIDTH];
                    addr += FINAL_DATA_WIDTH/8;
                end
            end
        endtask

        // Reset the shadow on a fresh reset assertion so post-reset cycles
        // do not inherit stale state.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            q_PCPlus4D     = '0;
            q_InstructionD = NOP;
            q_ValidD       = 1'b0;
            q_FetchExcD    = 1'b0;
            q_FetchExcCauseD = InstrAccessFault;
            itlb_clear();
        endtask:reset_phase

        // ── Emit-before-update reference model ───────────────────────────────
        virtual function void write (fetch_item t);
            bit          translate, hit, page, exc, vafault;
            logic [MMU_PPN_W-1:0] ppn;
            page_t       p;
            logic [63:0] pa;

            if(!t.rst)
                itlb_clear();                 // async reset clears every Valid

            // Translation of this cycle's PCF (combinational in the DUT)
            translate = (t.SatpMode != Bare) && (t.PrivMode != MachineMode);
            vafault   = translate && non_canonical(t);
            hit  = itlb_lookup(t, p);
            pa   = $unsigned(t.PCF);
            if(translate && hit)
            begin
                ppn = p.ppn;
                for(int b = 0; b < int'(p.level) * MMU_IDX_W; b++)
                    ppn[b] = t.PCF[12 + b];
                pa = {ppn, t.PCF[11:0]};
            end
            page = vafault ||
                   (translate && hit && pte_check(p.flags, 1, 0, t.PrivMode, t.MStatusSUM, t.MStatusMXR)) ||
                   (t.FaultI && !t.FaultAccI);
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            exc  = page || (t.FaultI && t.FaultAccI) ||
                   ((!translate || hit) && (((pa >> FINAL_ADDR_WIDTH) != 0) ||
                                            !pmp_ref.pmp_ok(PMP_PA_W'(pa), 4, 2, t.PrivMode)));

            exp.PCPlus4F     = t.PCF + 4;     // combinational, race-free
            exp.ITLBMissF    = translate && !hit && !vafault && !t.FaultI;
            exp.FaultClearI  = t.FlushD;

            // Emit before update for registers
            exp.PCPlus4D     = t.rst ? q_PCPlus4D : '0;
            exp.InstructionD = t.rst ? q_InstructionD : NOP;
            exp.ValidD       = t.rst ? q_ValidD : 1'b0;
            exp.FetchExcD    = t.rst ? q_FetchExcD : 1'b0;
            exp.FetchExcCauseD = t.rst ? q_FetchExcCauseD : InstrAccessFault;
            
            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            // 2) Advance shadow for the next clock edge (the cause is kept by a flush).
            if(!t.rst)
                q_FetchExcCauseD = InstrAccessFault;
            if(!t.rst || t.FlushD)
            begin
                q_PCPlus4D     = '0;
                q_InstructionD = NOP;                 // bubble
                q_ValidD       = 1'b0;
                q_FetchExcD    = 1'b0;
            end
            else if(!t.StallD)
            begin
                q_FetchExcD      = exc;
                q_FetchExcCauseD = page ? InstrPageFault : InstrAccessFault;
                q_InstructionD   = exc ? NOP : memory[pa[FINAL_ADDR_WIDTH-1:2]];
                q_PCPlus4D       = t.PCF + 4;
                q_ValidD         = 1'b1;
            end

            // 3) ITLB update at the same edge: a flush wins over a refill
            if(t.rst && t.TLBFlush)
                itlb_flush(t);
            else if(t.rst && t.RefillI)
            begin
                itlb[itlb_ptr].level     = t.RefillLevel;
                itlb[itlb_ptr].is_global = t.RefillFlags[6];
                itlb[itlb_ptr].asid      = t.RefillAsid;
                itlb[itlb_ptr].vpn       = t.RefillVPN;
                itlb[itlb_ptr].ppn       = t.RefillPPN;
                itlb[itlb_ptr].flags     = t.RefillFlags[5:0];
                itlb_valid[itlb_ptr]     = 1;
                itlb_ptr                 = (itlb_ptr + 1) % ITLB_ENTRIES;
            end
            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone input item for shadow - check for non-cloneable fields")
        endfunction:write

    endclass:fetch_predictor


endpackage: fetch_predictor_pkg
