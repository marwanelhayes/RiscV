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
// Sv32 (card B5.3): an ITLB model (8 entries, round robin, a flush drops a
// coincident refill; card B5.1) is filled from the walker's refill inputs, so
// ITLBMissF, the physical fetch address and the page fault (sv32_ref_pkg::
// pte_check) are exact. A held walk fault (FaultI) beats the TLB, and a page
// fault beats the PMP/RAM check of the physical address (Spike order).
// =============================================================================
package fetch_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import riscv_iss_pkg::riscv_iss;
    import sv32_ref_pkg::*;
    import fetch_item_pkg::*;

    localparam int ITLB_ENTRIES = 8;        // matches the ITLB's ENTRIES

    typedef struct
    {
        bit [19:0] vpn;
        bit        mega;
        bit [21:0] ppn;
        bit [5:0]  flags;                   // {D, A, U, X, W, R}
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

        // Lowest matching entry (refills follow misses, so at most one matches)
        function bit itlb_lookup (fetch_item t, output page_t p);
            foreach (itlb[i])
            begin
                if (itlb_valid[i] && (itlb[i].vpn[19:10] == t.PCF[31:22]) &&
                    (itlb[i].mega || (itlb[i].vpn[9:0] == t.PCF[21:12])))
                begin
                    p = itlb[i];
                    return 1;
                end
            end
            return 0;
        endfunction:itlb_lookup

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
            bit          translate, hit, page, exc;
            page_t       p;
            logic [63:0] pa;

            if(!t.rst)
                itlb_clear();                 // async reset clears every Valid

            // Translation of this cycle's PCF (combinational in the DUT)
            translate = t.SatpMode && (t.PrivMode != MachineMode);
            hit  = itlb_lookup(t, p);
            pa   = $unsigned(t.PCF);
            if(translate && hit)
                pa = p.mega ? {p.ppn[21:10], t.PCF[21:0]} : {p.ppn, t.PCF[11:0]};
            page = (translate && hit && pte_check(p.flags, 1, 0, t.PrivMode, t.MStatusSUM, t.MStatusMXR)) ||
                   (t.FaultI && !t.FaultAccI);
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            exc  = page || (t.FaultI && t.FaultAccI) ||
                   ((!translate || hit) && (((pa >> FINAL_ADDR_WIDTH) != 0) ||
                                            !pmp_ref.pmp_ok(PMP_PA_W'(pa), 4, 2, t.PrivMode)));

            exp.PCPlus4F     = t.PCF + 4;     // combinational, race-free
            exp.ITLBMissF    = translate && !hit && !t.FaultI;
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
                itlb_clear();
            else if(t.rst && t.RefillI)
            begin
                itlb[itlb_ptr].vpn   = t.RefillVPN;
                itlb[itlb_ptr].mega  = t.RefillMega;
                itlb[itlb_ptr].ppn   = t.RefillPPN;
                itlb[itlb_ptr].flags = t.RefillFlags;
                itlb_valid[itlb_ptr] = 1;
                itlb_ptr             = (itlb_ptr + 1) % ITLB_ENTRIES;
            end
            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone input item for shadow - check for non-cloneable fields")
        endfunction:write

    endclass:fetch_predictor


endpackage: fetch_predictor_pkg
