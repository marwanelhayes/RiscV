// Used by fetch_env_pkg.
package fetch_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import riscv_iss_pkg::riscv_iss;
    import vm_ref_pkg::*;
    import rvc_ref_pkg::rvc_expand;
    import fetch_item_pkg::*;

    localparam int ITLB_ENTRIES = 8;

    typedef struct
    {
        bit [2:0]            level;
        bit                  is_global;
        bit [MMU_ASID_W-1:0] asid;
        bit [MMU_VPN_W-1:0]  vpn;
        bit [MMU_PPN_W-1:0]  ppn;
        bit [5:0]            flags;
    } page_t;

    // Used by fetch_env_pkg.
    class fetch_predictor extends base_predictor #(fetch_item);

        `uvm_component_utils(fetch_predictor)

        riscv_iss pmp_ref = new();

        // Constructs the fetch_predictor component with its name and parent.
        function new (string name = "fetch_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        fetch_item shadow_inputs,exp_clone ,exp;

        localparam int DEPTH = (2**(FINAL_ADDR_WIDTH-2));
        localparam logic [INSTR_WIDTH-1:0] NOP = 32'h00_00_00_13;
        logic [INSTR_WIDTH-1:0] memory [DEPTH];

        logic [FINAL_DATA_WIDTH-1:0] q_PCPlus4D;
        logic [INSTR_WIDTH-1:0]      q_InstructionD;
        logic                        q_ValidD;
        logic                        q_FetchExcD;
        exc_cause_t                  q_FetchExcCauseD;
        logic                        q_IsCompressedD;
        logic                        q_FetchExcHiD;

        bit                          buf_valid;
        logic [15:0]                 buf_parcel;
        logic [FINAL_DATA_WIDTH-1:0] buf_pc;

        page_t itlb [ITLB_ENTRIES];
        bit    itlb_valid [ITLB_ENTRIES];
        int    itlb_ptr;

        localparam int DATA_BYTES = FINAL_DATA_WIDTH / 8;
        bit                          err_word [logic [FINAL_ADDR_WIDTH-1:0]];

        // Creates the expected fetch item and clears the instruction memory.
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
            q_IsCompressedD  = 1'b0;
            q_FetchExcHiD    = 1'b0;
            buf_valid        = 1'b0;
            itlb_clear();
        endfunction:build_phase

        // Invalidates all ITLB entries and resets the replacement pointer.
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

        // Returns whether a page's VPN covers the lookup VPN at its level.
        function bit vpn_covers (page_t p, bit [MMU_VPN_W-1:0] v);
            return ((p.vpn ^ v) & ~low_bits(p.level)) == '0;
        endfunction:vpn_covers

        // Lowest matching entry (refills follow misses, so at most one matches)
        function bit itlb_lookup (fetch_item t, logic [FINAL_DATA_WIDTH-1:0] va, output page_t p);
            foreach (itlb[i])
            begin
                if (itlb_valid[i] && (itlb[i].is_global || itlb[i].asid == t.SatpAsid) &&
                    vpn_covers(itlb[i], va[MMU_VPN_W+11:12]))
                begin
                    p = itlb[i];
                    return 1;
                end
            end
            return 0;
        endfunction:itlb_lookup

        // VA[63:va_bits-1] must all equal bit va_bits-1; only RV64 can break it.
        function bit non_canonical (fetch_item t, logic [FINAL_DATA_WIDTH-1:0] va);
            int top;
            if (FINAL_DATA_WIDTH == 32 || t.SatpMode == Bare)
                return 0;
            top = vm_va_bits(t.SatpMode) - 1;
            for (int b = top + 1; b < FINAL_DATA_WIDTH; b++)
                if (va[b] != va[top])
                    return 1;
            return 0;
        endfunction:non_canonical

        // 16-bit parcel at a physical address (the image holds 32-bit words, little endian).
        function logic [15:0] parcel_at (logic [63:0] pa);
            logic [INSTR_WIDTH-1:0] word;
            word = memory[pa[FINAL_ADDR_WIDTH-1:2]];
            if (pa[1])
                return word[31:16];
            return word[15:0];
        endfunction:parcel_at

        // The entry is removed when both the VA and the ASID part select it.
        function void itlb_flush (fetch_item t);
            foreach (itlb[i])
                if (itlb_valid[i] && (t.TLBFlushAnyVA || vpn_covers(itlb[i], t.TLBFlushVPN)) &&
                    (t.TLBFlushAnyAsid || (!itlb[i].is_global && itlb[i].asid == t.TLBFlushAsid)))
                    itlb_valid[i] = 0;
        endfunction:itlb_flush

        // Runs the predictor, capturing the instruction at each fetch because the program can change on the full core.
        virtual task run_phase(uvm_phase phase);
            virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH, CACHE_AXI_SIZE) bus;
            logic [FINAL_ADDR_WIDTH-1:0] addr;
            super.run_phase(phase);
            if(!uvm_config_db #(virtual axi_interface #(FINAL_DATA_WIDTH, FINAL_ADDR_WIDTH,
                    CACHE_AXI_SIZE))::get(this, "", "I_AXI", bus)) return;
            forever begin
                @(posedge bus.clk);
                if(bus.MARValid && bus.MARReady)
                    addr = bus.MARAddr;
                if(bus.MRRValid && bus.MRReady) begin
                    err_word.delete(addr / DATA_BYTES);
                    if(bus.MRRResp inside {AXI_SLVERR, AXI_DECERR})
                        err_word[addr / DATA_BYTES] = 1'b1;
                    else
                        for(int i = 0; i < FINAL_DATA_WIDTH/INSTR_WIDTH; i++)
                            memory[(addr >> 2) + i] = bus.MRRData[i*INSTR_WIDTH +: INSTR_WIDTH];
                    addr += FINAL_DATA_WIDTH/8;
                end
            end
        endtask

        // Reset the shadow on a fresh reset assertion so post-reset cycles
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            q_PCPlus4D     = '0;
            q_InstructionD = NOP;
            q_ValidD       = 1'b0;
            q_FetchExcD    = 1'b0;
            q_FetchExcCauseD = InstrAccessFault;
            q_IsCompressedD  = 1'b0;
            q_FetchExcHiD    = 1'b0;
            buf_valid        = 1'b0;
            itlb_clear();
        endtask:reset_phase

        // Emits the expected item for t and then updates the reference model.
        virtual function void write (fetch_item t);
            bit          translate, hit, page, exc, vafault;
            bit          raw, high, comp, split, read, fill;
            logic [MMU_PPN_W-1:0] ppn;
            page_t       p;
            logic [63:0] pa;
            logic [FINAL_DATA_WIDTH-1:0] va;
            logic [15:0] parcel, parcel_up;

            if(!t.rst)
            begin
                itlb_clear();
                buf_valid = 1'b0;
                err_word.delete();
            end

            high = buf_valid && (buf_pc == t.PCF) && (buf_parcel[1:0] == 2'b11);
            va   = high ? t.PCF + 2 : t.PCF;

            translate = (t.SatpMode != Bare) && (t.PrivMode != MachineMode);
            vafault   = translate && non_canonical(t, va);
            hit  = itlb_lookup(t, va, p);
            pa   = $unsigned(va);
            if(translate && hit)
            begin
                ppn = p.ppn;
                for(int b = 0; b < int'(p.level) * MMU_IDX_W; b++)
                    ppn[b] = va[12 + b];
                pa = {ppn, va[11:0]};
            end
            page = vafault ||
                   (translate && hit && pte_check(p.flags, 1, 0, t.PrivMode, t.MStatusSUM, t.MStatusMXR)) ||
                   (t.FaultI && !t.FaultAccI);
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            exc  = page || (t.FaultI && t.FaultAccI) ||
                   ((!translate || hit) && (((pa >> FINAL_ADDR_WIDTH) != 0) ||
                                            !pmp_ref.pmp_ok(PMP_PA_W'(pa & ~64'd3), 4, 2, t.PrivMode)));

            exp.ITLBMissF    = translate && !hit && !vafault && !t.FaultI;
            exp.FaultClearI  = t.FlushD;

            raw   = (t.CacheHitRawF === 1'b1);
            read  = !t.FenceIM && !exp.ITLBMissF && !exc;
            if(raw && read && err_word.exists(pa[FINAL_ADDR_WIDTH-1:0] / DATA_BYTES))
            begin
                exc     = 1'b1;
                read    = 1'b0;
                if(!t.StallD)
                    err_word.delete(pa[FINAL_ADDR_WIDTH-1:0] / DATA_BYTES);
            end
            parcel = '0;
            parcel_up = '0;
            if(read && raw)
            begin
                parcel    = parcel_at(pa);
                parcel_up = parcel_at({pa[63:2], 2'b10});
            end
            comp  = !high && read && raw && (parcel[1:0] != 2'b11);
            split = read && raw && t.PCF[1] && !high && !comp;
            fill  = read && raw && (!t.StallD || split);
            exp.PCPlus4F     = t.PCF + (comp ? 2 : 4);
            exp.FetchVAddrF  = va;
            exp.CacheHitF    = raw && !split;

            exp.PCPlus4D     = t.rst ? q_PCPlus4D : '0;
            exp.InstructionD = t.rst ? q_InstructionD : NOP;
            exp.ValidD       = t.rst ? q_ValidD : 1'b0;
            exp.FetchExcD    = t.rst ? q_FetchExcD : 1'b0;
            exp.FetchExcCauseD = t.rst ? q_FetchExcCauseD : InstrAccessFault;
            exp.IsCompressedD = t.rst ? q_IsCompressedD : 1'b0;
            exp.FetchExcHiD   = t.rst ? q_FetchExcHiD : 1'b0;
            
            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            if(!t.rst)
                q_FetchExcCauseD = InstrAccessFault;
            if(!t.rst || t.FlushD)
            begin
                q_PCPlus4D     = '0;
                q_InstructionD = NOP;
                q_ValidD       = 1'b0;
                q_FetchExcD    = 1'b0;
                q_IsCompressedD = 1'b0;
                q_FetchExcHiD  = 1'b0;
            end
            else if(!t.StallD)
            begin
                q_FetchExcD      = exc;
                q_FetchExcCauseD = page ? InstrPageFault : InstrAccessFault;
                if(exc)
                    q_InstructionD = NOP;
                else if(high)
                    q_InstructionD = {parcel, buf_parcel};
                else if(comp)
                    q_InstructionD = rvc_expand(parcel, FINAL_DATA_WIDTH);
                else
                    q_InstructionD = {parcel_up, parcel};
                q_PCPlus4D       = exp.PCPlus4F;
                q_ValidD         = 1'b1;
                q_IsCompressedD  = comp;
                q_FetchExcHiD    = high && exc;
            end

            if(!t.rst || t.FlushD)
                buf_valid = 1'b0;
            else if(fill)
            begin
                buf_valid  = 1'b1;
                buf_parcel = parcel_up;
                buf_pc     = (va & ~FINAL_DATA_WIDTH'(3)) | FINAL_DATA_WIDTH'(2);
            end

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
