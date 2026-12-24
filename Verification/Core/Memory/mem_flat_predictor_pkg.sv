// Used by mem_env_pkg.
package mem_flat_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import riscv_iss_pkg::riscv_iss;
    import vm_ref_pkg::*;
    import mem_item_pkg::*;

    typedef enum {WALK_LEAF, WALK_PAGE, WALK_ACCESS} walk_t;

    typedef struct
    {
        bit          exc;
        bit          denied;
        bit          page;
        bit          bus;
        logic [63:0] pa;
    } part_t;

    // Used by mem_env as the predictor type.
    class mem_flat_predictor extends base_predictor #(mem_item);

        `uvm_component_utils(mem_flat_predictor)

        riscv_iss pmp_ref = new();

        covergroup perm_cg with function sample (priv_mode_t mode, bit sum, bit mxr, bit [2:0] uxr, bit store);
            PermMode_cg: coverpoint mode
            {
                bins user       = {UserMode};
                bins supervisor = {SupervisorMode};
            }
            Sum_cg: coverpoint sum;
            Mxr_cg: coverpoint mxr;
            Leaf_cg: coverpoint uxr
            {
                bins leaf[] = {3'b001, 3'b010, 3'b011, 3'b101, 3'b110, 3'b111};
            }
            Store_cg: coverpoint store;
            Perm_cx: cross PermMode_cg, Sum_cg, Mxr_cg, Leaf_cg, Store_cg;
        endgroup:perm_cg

        // Constructs the predictor with the given name and parent.
        function new (string name = "mem_flat_predictor", uvm_component parent = null);
            super.new(name,parent);
            perm_cg = new();
        endfunction:new

        mem_item exp, exp_clone, shadow_inputs;

        localparam int DATA_BYTES = FINAL_DATA_WIDTH / 8;
        localparam int PTE_BYTES  = FINAL_DATA_WIDTH / 8;
        localparam int BYTE_OFF_W = $clog2(DATA_BYTES);
        localparam int DEPTH      = 2**(FINAL_ADDR_WIDTH - BYTE_OFF_W);
        typedef logic [FINAL_DATA_WIDTH-1:0] x_t;

        string bkdr_path;

        logic signed [FINAL_DATA_WIDTH-1:0] mem_ref [DEPTH];

        logic prev_rst = 1'b1;
        bit low_complete;

        bit                          res_valid;
        logic [63:0]                 res_addr;

        bit                          q_FaultI, q_FaultAccI, q_ifault, q_iacc;

        logic                               q_ValidW;
        logic                               q_LoadW;
        logic signed [FINAL_DATA_WIDTH-1:0] q_ReadDataW;
        gpr_t                               q_RdW;
        logic                               q_RegWriteW;
        selector_t                          q_SelectorW;
        logic [FINAL_DATA_WIDTH-1:0]        q_PCPlus4W;
        logic [FINAL_DATA_WIDTH-1:0]        q_CsrOutW;
        logic signed [FINAL_DATA_WIDTH-1:0] q_ALUOutW;
        fpr_t                               q_RdFW;
        logic [FINAL_FLP_WIDTH-1:0]         q_FPUOutW;
        logic [FINAL_FLP_WIDTH-1:0]         q_FpLoadData;
        move_operation_t                    q_MoveOperationW;
        logic                               q_FPURegWriteW;
logic                               q_FpLoadW;

        // Creates the expected item and fetches the backdoor path, then resets the shadow state.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp      = mem_item::type_id::create("exp");
            if(!uvm_config_db #(string)::get(this,"","BKDR_PATH",bkdr_path))
                bkdr_path = "mem_top.DataMem.mem";
            reset_shadow();
        endfunction:build_phase

        // Resets the shadow state and clears the reference memory.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            res_valid = 1'b0;
            reset_shadow();
            foreach(mem_ref[i])
                mem_ref[i] = '0;
        endtask:reset_phase

        // Mirror the memory_stage MEM/WB reset block (output defaults only).
        function void reset_shadow ();
            q_ValidW         = 1'b0;
            q_LoadW          = 1'b0;
            q_RdW            = zero;
            q_RegWriteW      = 1'b0;
            q_SelectorW      = ALUToReg;
            q_ALUOutW        = '0;
            q_ReadDataW      = '0;
            q_PCPlus4W       = '0;
            q_CsrOutW        = '0;
            q_RdFW           = f0;
            q_FPUOutW        = '0;
            q_FpLoadData     = '0;
            q_MoveOperationW = FPUToFPU;
            q_FPURegWriteW   = 1'b0;
            q_FpLoadW        = 1'b0;
        endfunction:reset_shadow

        // Rebuilds the flat reference image from the DUT's data memory on a backdoor realign.
        function void resync_from_memory ();
            logic [FINAL_DATA_WIDTH-1:0] word;
            for(int i = 0; i < DEPTH; i++)
            begin
                if(uvm_hdl_read($sformatf("%s[%0d]", bkdr_path, i), word))
                    mem_ref[i] = word;
            end
        endfunction:resync_from_memory

        // Checks that the RAM holds every committed store, as a completed FENCE.I requires.
        function void check_ram ();
            logic [FINAL_DATA_WIDTH-1:0] word;
            for(int i = 0; i < DEPTH; i++)
            begin
                if(!uvm_hdl_read($sformatf("%s[%0d]", bkdr_path, i), word) || (word !== x_t'(mem_ref[i])))
                begin
                    `uvm_error(get_type_name(), $sformatf("after FENCE.I, RAM word %0d is %0h, expected %0h", i, word, mem_ref[i]))
                    return;
                end
            end
        endfunction:check_ram

        // Reports whether the sequence fails the bus read of the aligned block of nbytes at pa, or the uncached transfer to it.
        function automatic bit bus_err (mem_item t, logic [63:0] pa, int nbytes);
            logic [63:0] first = pa & ~64'(nbytes - 1);
            return t.rst && ((t.InjResp === AXI_SLVERR) || (t.InjResp === AXI_DECERR)) &&
                   (first <= t.InjHi) && (first + 64'(nbytes - 1) >= t.InjLo);
        endfunction:bus_err

        // Reports whether pa lies in the top 4 KiB of RAM, which is I/O: uncached, with no AMO, LR, SC or PTEs.
        function automatic bit in_io (logic [63:0] pa);
            return mem_item::dut_has_io && (pa >= IO_BASE) && (pa < IO_LIMIT);
        endfunction:in_io

        // Reports whether va is non-canonical, since VA[63:va_bits-1] must all equal bit va_bits-1, which only RV64 can break.
        function automatic bit non_canonical (mem_item t, logic [63:0] va);
            int top;
            if (FINAL_DATA_WIDTH == 32 || t.SatpMode == Bare)
                return 0;
            top = vm_va_bits(t.SatpMode) - 1;
            for (int b = top + 1; b < FINAL_DATA_WIDTH; b++)
                if (va[b] != va[top])
                    return 1;
            return 0;
        endfunction:non_canonical

        // Walks va over mem_ref through steps 2 to 5 of the page-table walk for vm_levels(mode) levels with 4 or 8 byte PTEs.
        function automatic walk_t walk (mem_item t, logic [63:0] va, output logic [63:0] pte, output int leaf_level);
            logic [MMU_PA_W-1:0]  a;
            logic [MMU_PPN_W-1:0] base;
            logic [MMU_IDX_W-1:0] seg;
            base = t.SatpPpn;
            pte  = '0;
            leaf_level = 0;
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            for(int level = vm_levels(t.SatpMode) - 1; level >= 0; level--)
            begin
                seg = MMU_IDX_W'(va >> (12 + level * MMU_IDX_W));
                a = {base, seg, MMU_PTE_OFF_W'(0)};
                if(((a >> FINAL_ADDR_WIDTH) != 0) || in_io(a) || !pmp_ref.pmp_ok(PMP_PA_W'(a), PTE_BYTES, 0, SupervisorMode))
                    return WALK_ACCESS;
                if(bus_err(t, 64'(a), DATA_BYTES))
                    return WALK_ACCESS;
                pte  = 64'(x_t'(mem_ref[a >> BYTE_OFF_W]) >> (8 * (a % DATA_BYTES)));
                if (PTE_BYTES == 4)
                    pte = pte & 64'hFFFF_FFFF;
                leaf_level = level;
                // Selects the next walk step from the page-table entry kind.
                case(pte_eval(pte, level))
                    PTE_POINTER: base = pte[MMU_PPN_W+9:10];
                    PTE_LEAF:    return WALK_LEAF;
                    default:     return WALK_PAGE;
                endcase
            end
            return WALK_PAGE;
        endfunction:walk

        // Reports whether the M access is an LR, SC or AMO* at an address that is not a multiple of its size.
        function automatic bit atomic_misaligned (mem_item t);
            return t.AmoM && ((t.ALUOutM % (1 << t.funct3M[1:0])) != 0);
        endfunction:atomic_misaligned

        // Returns the data exception cause of the M access; a misaligned atomic is address-misaligned on a page fault and past the end of an accessible page.
        function automatic exc_cause_t data_cause (mem_item t, bit page, bit denied);
            if(atomic_misaligned(t) && (page || (!denied && (int'(t.ALUOutM[11:0]) + (1 << t.funct3M[1:0]) > 4096))))
                return t.MemWriteM ? StoreAddrMisaligned : LoadAddrMisaligned;
            if(page)
                return t.MemWriteM ? StorePageFault : LoadPageFault;
            return t.MemWriteM ? StoreAccessFault : LoadAccessFault;
        endfunction:data_cause

        // Reports whether a load or store in MEM can touch memory.
        function automatic bit mem_access (mem_item t);
            return t.ValidM && (t.MemReadM || t.MemWriteM) && !t.TrapPendingM;
        endfunction:mem_access

        // Checks one part of the M access of nbytes bytes at va through the canonical, walk, leaf, PMP and RAM checks.
        function automatic part_t check_part (mem_item t, logic [63:0] va, int nbytes);
            part_t       r;
            logic [63:0] pte;
            int          level;
            walk_t       k;
            logic [MMU_PPN_W-1:0] ppn;
            r.exc  = 0;
            r.denied = 0;
            r.page = 0;
            r.bus  = 0;
            r.pa   = va;
            if((t.SatpMode != Bare) && (t.DataMode != MachineMode))
            begin
                if(non_canonical(t, va))
                begin
                    r.exc  = 1;
                    r.page = 1;
                    return r;
                end
                k = walk(t, va, pte, level);
                if(k == WALK_ACCESS)
                begin
                    r.exc = 1;
                    r.denied = 1;
                    return r;
                end
                if(k == WALK_LEAF)
                    perm_cg.sample(t.DataMode, t.MStatusSUM, t.MStatusMXR, {pte[4], pte[3], pte[1]}, t.MemWriteM);
                r.page = (k == WALK_PAGE) ||
                         pte_check({pte[7], pte[6], pte[4], pte[3], pte[2], pte[1]}, 0, t.MemWriteM,
                                   t.DataMode, t.MStatusSUM, t.MStatusMXR);
                if(r.page)
                begin
                    r.exc = 1;
                    return r;
                end
                ppn = pte[MMU_PPN_W+9:10];
                for(int b = 0; b < level * MMU_IDX_W; b++)
                    ppn[b] = va[12 + b];
                r.pa = {ppn, va[11:0]};
            end
            pmp_ref.pmpcfg  = t.PmpCfg;
            pmp_ref.pmpaddr = t.PmpAddr;
            r.denied = ((r.pa >> FINAL_ADDR_WIDTH) != 0) ||
                    (in_io(r.pa) && (t.AmoM || ((t.ALUOutM % (1 << t.funct3M[1:0])) != 0) || ((1 << t.funct3M[1:0]) > DATA_BYTES))) ||
                    !pmp_ref.pmp_ok(PMP_PA_W'(r.pa), nbytes, int'(t.MemWriteM), t.DataMode);
            r.exc = r.denied || atomic_misaligned(t);
            r.bus = !r.exc && bus_err(t, r.pa, (t.MemWriteM && !in_io(r.pa)) ? MIS_LINE_BYTES : DATA_BYTES);
            return r;
        endfunction:check_part

        // Splits the M access into a low part, which runs to the end of the page, and a high part used only across a word.
        function automatic void access_parts (mem_item t, output part_t lo, output part_t hi, output bit cross_word,
                                              output bit cross_page, output logic [63:0] hi_va, output int lo_bytes);
            logic [63:0] va;
            int          size, word_off, page_off;
            va         = $unsigned(t.ALUOutM);
            lo         = '{exc: 0, denied: 0, page: 0, bus: 0, pa: va};
            hi         = '{exc: 0, denied: 0, page: 0, bus: 0, pa: 64'(0)};
            hi_va      = va;
            lo_bytes   = 0;
            cross_word = 0;
            cross_page = 0;
            if(!mem_access(t))
                return;
            size       = 1 << t.funct3M[1:0];
            word_off   = int'(va % DATA_BYTES);
            page_off   = int'(va % 4096);
            cross_word = !t.AmoM && (word_off + size > DATA_BYTES);
            cross_page = cross_word && (page_off + size > 4096);
            hi_va      = 64'(x_t'(va + 64'(DATA_BYTES - word_off)));
            if(page_off + size > 4096)
                lo_bytes = 4096 - page_off;
            else
                lo_bytes = size;
            lo = check_part(t, va, lo_bytes);
            if(cross_word)
                hi = check_part(t, hi_va, size - (DATA_BYTES - word_off));
        endfunction:access_parts

        // Returns the fault of the part in MEM this cycle, and none while PTWBusy is set, with the high part of a split store first.
        function automatic bit data_exc (mem_item t, part_t lo, part_t hi, bit cross_word, logic [63:0] hi_va,
                                         output bit page, output logic [63:0] tval);
            page = 0;
            tval = $unsigned(t.ALUOutM);
            if(!mem_access(t) || t.PTWBusy)
                return 0;
            if(lo.bus && !(cross_word && t.MemWriteM))
                return 1;
            if(t.rst && cross_word && !lo.exc && (low_complete || !t.StallW) && (hi.exc || hi.bus || !lo.bus))
            begin
                page = hi.page;
                tval = hi_va;
                return hi.exc || hi.bus;
            end
            page = lo.page;
            return lo.exc || lo.bus;
        endfunction:data_exc

        // Computes the architectural load or store result and memory update for one item.
        function void flat_predict (mem_item t);
            part_t       lo, hi;
            bit          cross_word, cross_page, exc, hi_only;
            logic [63:0] hi_va, bpa;
            int unsigned word_addr, lane;
            int          lo_bytes, size;
            logic [63:0] v, sdata;
            access_parts(t, lo, hi, cross_word, cross_page, hi_va, lo_bytes);
            hi_only   = t.MemWriteM && cross_word && lo.bus && !hi.exc && !hi.bus;
            exc       = lo.exc || lo.bus || (cross_word && (hi.exc || hi.bus));
            size      = 1 << t.funct3M[1:0];
            q_LoadW   = t.MemReadM && !t.TrapPendingM && !exc;
            q_ReadDataW = '0;
            q_FpLoadData = '0;
            if(t.TrapPendingM || (exc && !hi_only))
                return;
            if(t.AmoM)
            begin
                word_addr = lo.pa[FINAL_ADDR_WIDTH-1:0] >> BYTE_OFF_W;
                atomic_predict(t, lo.pa, word_addr, int'(lo.pa[FINAL_ADDR_WIDTH-1:0] % DATA_BYTES), size);
                return;
            end
            v = '0;
            sdata = 64'(t.WriteDataM);
            if((DATA_BYTES == 4) && (size == 8))
                sdata = t.FpStoreDataM;
            for(int i = 0; i < size; i++)
            begin
                if(cross_page && (i >= lo_bytes))
                    bpa = hi.pa + 64'(i - lo_bytes);
                else
                    bpa = lo.pa + 64'(i);
                word_addr = bpa[FINAL_ADDR_WIDTH-1:0] >> BYTE_OFF_W;
                lane      = bpa[FINAL_ADDR_WIDTH-1:0] % DATA_BYTES;
                if(t.MemWriteM && !(hi_only && (i < DATA_BYTES - int'($unsigned(t.ALUOutM) % DATA_BYTES))))
                    mem_ref[word_addr][8*lane +: 8] = sdata[8*i +: 8];
                if(t.MemReadM)
                    v[8*i +: 8] = mem_ref[word_addr][8*lane +: 8];
            end
            if(t.MemReadM)
            begin
                // Extends the loaded bytes according to the load width.
                case(load_store_t'(t.funct3M))
                    B:       q_ReadDataW = x_t'(signed'(v[7:0]));
                    HW:      q_ReadDataW = x_t'(signed'(v[15:0]));
                    W:       q_ReadDataW = x_t'(signed'(v[31:0]));
                    BU:      q_ReadDataW = x_t'(v[7:0]);
                    HWU:     q_ReadDataW = x_t'(v[15:0]);
                    WU:      q_ReadDataW = x_t'(v[31:0]);
                    default: q_ReadDataW = x_t'(v);
                endcase
                q_FpLoadData = {32'hFFFF_FFFF, v[31:0]};
                if(size == 8)
                    q_FpLoadData = v;
            end
        endfunction:flat_predict

        // Computes the LR, SC and AMO* results, with .W sign-extending the old value into rd.
        function void atomic_predict (mem_item t, logic [63:0] pa, int unsigned word_addr, int unsigned off, int unsigned size);
            x_t old, src, nv;
            bit ok;
            old = x_t'(mem_ref[word_addr]) >> (8*off);
            src = t.WriteDataM;
            if(size == 4)
            begin
                old = x_t'(signed'(old[31:0]));
                src = x_t'(signed'(src[31:0]));
            end
            q_LoadW = 1'b1;
            // Computes the AMO result and its memory update for the operation.
            case(t.AmoOpM)
                AMO_LR: begin
                    q_ReadDataW = old;
                    res_valid = 1'b1;
                    res_addr = pa;
                    return;
                end
                AMO_SC: begin
                    ok = res_valid && (res_addr == pa);
                    q_ReadDataW = ok ? '0 : x_t'(1);
                    res_valid = 1'b0;
                    if(!ok)
                        return;
                    nv = src;
                end
                AMO_SWAP: nv = src;
                AMO_ADD:  nv = old + src;
                AMO_XOR:  nv = old ^ src;
                AMO_AND:  nv = old & src;
                AMO_OR:   nv = old | src;
                AMO_MIN:  nv = ($signed(old) < $signed(src)) ? old : src;
                AMO_MAX:  nv = ($signed(old) > $signed(src)) ? old : src;
                AMO_MINU: nv = (size == 4) ? ((old[31:0] < src[31:0]) ? old : src) : ((old < src) ? old : src);
                default:  nv = (size == 4) ? ((old[31:0] > src[31:0]) ? old : src) : ((old > src) ? old : src);
            endcase
            if(t.AmoOpM != AMO_SC)
                q_ReadDataW = old;
            for(int i = 0; i < size; i++)
                mem_ref[word_addr][8*(off+i) +: 8] = nv[8*i +: 8];
        endfunction:atomic_predict

        // Computes the NEXT-cycle *W passthrough shadow from this cycle's *M inputs.
        function void update_shadow (mem_item t);
            q_ValidW         = t.ValidM;
            q_RdW            = t.RdM;
            q_RegWriteW      = t.RegWriteM;
            q_SelectorW      = t.SelectorM;
            q_ALUOutW        = t.ALUOutM;
            q_CsrOutW        = t.CsrOutM;
            q_PCPlus4W       = t.PCPlus4M;
            q_RdFW           = t.RdFM;
            q_FpLoadW        = t.FpLoadM;
            if(t.FpLoadM)
                q_FPUOutW    = q_FpLoadData;
            else
                q_FPUOutW    = t.FPUOutM;
            q_MoveOperationW = t.MoveOperationM;
            q_FPURegWriteW   = t.FPURegWriteM;
        endfunction:update_shadow

        // Emits the expected item from the current shadow, then advances the shadow with the new item.
        virtual function void write (mem_item t);
            bit          exc, page, cross_word, cross_page;
            logic [63:0] tval, hi_va;
            int          lo_bytes;
            part_t       lo, hi;
            logic [63:0] ipte;
            int          ilevel;
            walk_t       ik;
            if(!t.rst)
            begin
                res_valid = 1'b0;
                reset_shadow();
                if(prev_rst)
                    resync_from_memory();
            end
            prev_rst = t.rst;

            exp.ValidW         = q_ValidW;
            access_parts(t, lo, hi, cross_word, cross_page, hi_va, lo_bytes);
            exc = data_exc(t, lo, hi, cross_word, hi_va, page, tval);
            exp.DataExcM       = exc;
            exp.chk_exc        = !((lo.bus || hi.bus) && t.StallW);
            exp.DataExcCauseM  = data_cause(t, page, lo.denied);
            exp.DataTvalM      = tval[FINAL_DATA_WIDTH-1:0];
            exp.chk_part       = t.rst && !t.StallW && mem_access(t) && cross_word && !lo.exc && !hi.exc &&
                                 !lo.bus && !hi.bus;
            if(t.MemWriteM)
                exp.LastPart   = MisLoWr;
            else
                exp.LastPart   = MisHi;

            ik = walk(t, $unsigned(t.VAddrI), ipte, ilevel);
            exp.ITLBWaitF      = t.ITLBMissF && t.ValidM && (t.MemReadM || t.MemWriteM || t.FenceIM);
            exp.RefillI        = t.RefillI && t.ITLBMissF && (ik == WALK_LEAF);
            exp.RefillVPN      = t.VAddrI[MMU_VPN_W+11:12];
            exp.RefillPPN      = ipte[MMU_PPN_W+9:10];
            exp.RefillLevel    = 3'(ilevel);
            exp.RefillFlags    = {ipte[5], ipte[7], ipte[6], ipte[4], ipte[3], ipte[2], ipte[1]};
            exp.RefillAsid     = t.SatpAsid;
            exp.FaultI         = t.rst && (q_FaultI || (t.FaultI && q_ifault));
            exp.FaultAccI      = q_FaultI ? q_FaultAccI : q_iacc;
            q_FaultI           = t.rst && t.FaultI && !t.FaultClearI;
            q_FaultAccI        = t.FaultAccI;
            q_ifault           = t.rst && t.ITLBMissF && (ik != WALK_LEAF);
            q_iacc             = (ik == WALK_ACCESS);
            exp.chk_readdata   = q_LoadW;
            exp.ReadDataW      = q_ReadDataW;
            exp.RdW            = q_RdW;
            exp.RegWriteW      = q_RegWriteW;
            exp.SelectorW      = q_SelectorW;
            exp.PCPlus4W       = q_PCPlus4W;
            exp.CsrOutW        = q_CsrOutW;
            exp.ALUOutW        = q_ALUOutW;
            exp.RdFW           = q_RdFW;
            exp.FPUOutW        = q_FPUOutW;
            exp.chk_fpuout     = !q_FpLoadW || q_LoadW;
            exp.MoveOperationW = q_MoveOperationW;
            exp.FPURegWriteW   = q_FPURegWriteW;

            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            if(!t.rst || !t.StallW)
                low_complete = 1'b0;
            else if(cross_word && !lo.exc && !t.PTWBusy && t.CacheHitC &&
                    ((t.SatpMode == Bare) || (t.DataMode == MachineMode) || t.DTLBHit))
                low_complete = 1'b1;

            if(t.rst && !t.StallW)
            begin
                flat_predict(t);
                if((t.FenceReq === 1'b1) && t.FenceIM && t.ValidM && !t.TrapPendingM)
                    check_ram();
                if(t.FlushW)
                begin
                    reset_shadow();
                    q_LoadW = 1'b1;
                end
                else
                    update_shadow(t);
            end

            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone input item for shadow - check for non-cloneable fields")
        endfunction:write
    endclass:mem_flat_predictor
endpackage:mem_flat_predictor_pkg
