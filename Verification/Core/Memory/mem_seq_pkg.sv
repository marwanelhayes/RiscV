// Used by mem_test_pkg.
package mem_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import mem_item_pkg::*;

    // Used by mem_test as the sequence type.
    class mem_seq extends base_seq #(mem_item);

        `uvm_object_utils(mem_seq)

        // Constructs the memory sequence and sets its item count.
        function new (string name = "mem_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:mem_seq

    // Instantiated in mem_test as main_sequence_no_rst.
    class mem_seq_no_rst extends base_seq #(mem_item);

        `uvm_object_utils(mem_seq_no_rst)

        // Constructs the reset-free memory sequence and sets its item count.
        function new (string name = "mem_seq_no_rst");
            super.new(name);
            num_items = 250000;
        endfunction:new

        // Randomizes one item with the reset flag set.
        virtual function bit randomize_item ();
            return item.randomize() with {item.rst == 1;};
        endfunction:randomize_item

    endclass:mem_seq_no_rst

    // Used by mem_test as directed_sequence.
    class mem_directed_seq extends base_seq #(mem_item);

        `uvm_object_utils(mem_directed_seq)

        typedef logic [FINAL_DATA_WIDTH-1:0] x_t;

        localparam int HANG_CYCLES = 10000;
        localparam vm_mode_t VM    = (FINAL_DATA_WIDTH == 64) ? Sv39 : Sv32;

        virtual mem_interface      vif;
        int                        ways, stride;
        vm_mode_t                  satp;
        priv_mode_t                priv;
        bit                        sum, mxr;
        logic [7:0]                cfg [PMP_ENTRIES];
        logic [PMP_ADDR_W-1:0]     addr [PMP_ENTRIES];

        // Constructs the directed sequence.
        function new (string name = "mem_directed_seq");
            super.new(name);
            defaults();
        endfunction:new

        // Selects M mode, Bare translation and one PMP entry that allows all memory.
        function void defaults ();
            satp    = Bare;
            priv    = MachineMode;
            sum     = 0;
            mxr     = 0;
            cfg     = '{default: '0};
            addr    = '{default: '0};
            cfg[0]  = 8'h1f;
            addr[0] = '1;
        endfunction:defaults

        // Returns a bubble item that carries the current privilege and translation state.
        function mem_item idle ();
            mem_item it = mem_item::type_id::create("it");
            it.rst             = 1'b1;
            it.DataMode        = priv;
            it.PmpCfg          = cfg;
            it.PmpAddr         = addr;
            it.ValidM          = 1'b0;
            it.TrapPendingM    = 1'b0;
            it.MemReadM        = 1'b0;
            it.MemWriteM       = 1'b0;
            it.AmoM            = 1'b0;
            it.AmoOpM          = AMO_ADD;
            it.ALUOutM         = '0;
            it.WriteDataM      = '0;
            it.PCPlus4M        = '0;
            it.RdM             = zero;
            it.funct3M         = W;
            it.RegWriteM       = 1'b0;
            it.CsrOutM         = '0;
            it.SelectorM       = ALUToReg;
            it.RdFM            = f0;
            it.FPUOutM         = '0;
            it.FpStoreDataM    = '0;
            it.MoveOperationM  = FPUToFPU;
            it.FPURegWriteM    = 1'b0;
            it.FpLoadM         = 1'b0;
            it.SatpMode        = satp;
            it.SatpAsid        = '0;
            it.MStatusSUM      = sum;
            it.MStatusMXR      = mxr;
            it.TLBFlush        = 1'b0;
            it.TLBFlushAnyVA   = 1'b0;
            it.TLBFlushAnyAsid = 1'b0;
            it.TLBFlushVPN     = '0;
            it.TLBFlushAsid    = '0;
            return it;
        endfunction:idle

        // Returns a load or a store of the given size at va, with random store data.
        function mem_item mem_op (x_t va, bit store, load_store_t size = W);
            mem_item it = idle();
            it.ValidM     = 1'b1;
            it.MemReadM   = !store;
            it.MemWriteM  = store;
            it.ALUOutM    = va;
            it.funct3M    = size;
            it.WriteDataM = x_t'({$urandom, $urandom});
            if (!store)
            begin
                it.RegWriteM = 1'b1;
                it.RdM       = gpr_t'(5);
                it.SelectorM = MemToReg;
            end
            return it;
        endfunction:mem_op

        // Returns an LR, SC or AMO* item of the given size at va.
        function mem_item atomic (amo_op_t op, x_t va, load_store_t size = W);
            mem_item it = mem_op(va, op != AMO_LR, size);
            it.MemReadM  = (op != AMO_SC);
            it.AmoM      = 1'b1;
            it.AmoOpM    = op;
            it.RegWriteM = 1'b1;
            it.RdM       = gpr_t'(5);
            it.SelectorM = MemToReg;
            return it;
        endfunction:atomic

        // Returns a W item on RV64 with the upper half of rs2 nonzero and unlike the sign extension of its lower half.
        function mem_item high_rs2 (mem_item it);
            if (FINAL_DATA_WIDTH == 64 && it.funct3M == W)
            begin
                if (it.WriteDataM[31])
                    it.WriteDataM[FINAL_DATA_WIDTH-1 -: 32] = 32'h5A5A_5A5A;
                else
                    it.WriteDataM[FINAL_DATA_WIDTH-1 -: 32] = 32'hA5A5_A5A5;
            end
            return it;
        endfunction:high_rs2

        // Returns a FENCE.I item.
        function mem_item fencei ();
            mem_item it = idle();
            it.ValidM   = 1'b1;
            it.FenceReq = 1'b1;
            return it;
        endfunction:fencei

        // Returns an M-mode store of a leaf entry of the level-0 page table.
        function mem_item pte_store (int idx, int ppn, logic [7:0] flags);
            x_t      pa = (x_t'(table_ppn(0)) << 12) + x_t'(idx * PTE_BYTES);
            mem_item it = mem_op(pa, 1, (FINAL_DATA_WIDTH == 64) ? D : W);
            it.DataMode   = MachineMode;
            it.WriteDataM = (x_t'(ppn) << 10) | x_t'(flags);
            return it;
        endfunction:pte_store

        // Drives one item for one clock, whether or not MEM takes it.
        task send (mem_item it);
            item = it;
            start_item(item);
            finish_item(item);
        endtask:send

        // Drives an item until MEM takes it, and fails when MEM stays stalled.
        task issue (mem_item it);
            repeat (HANG_CYCLES)
            begin
                send(it);
                if (vif.pck.StallW === 1'b0)
                    return;
            end
            `uvm_fatal(get_type_name(), $sformatf("MEM stalled for %0d cycles", HANG_CYCLES))
        endtask:issue

        // Returns the item with an error response on the bus transfers to physical addresses lo to hi.
        function mem_item failing (mem_item it, axi_resp_t resp, logic [63:0] lo = '0, logic [63:0] hi = '1);
            it.InjResp = resp;
            it.InjLo   = lo;
            it.InjHi   = hi;
            return it;
        endfunction:failing

        // Executes SFENCE.VMA for all addresses, which also applies the translation mode and the PMP registers.
        task sfence (axi_resp_t resp = AXI_OKAY, logic [63:0] lo = '0, logic [63:0] hi = '1);
            mem_item it = failing(idle(), resp, lo, hi);
            it.TLBFlush        = 1'b1;
            it.TLBFlushAnyVA   = 1'b1;
            it.TLBFlushAnyAsid = 1'b1;
            issue(it);
        endtask:sfence

        // Holds reset for three clocks, then waits for MEM to advance.
        task pulse_reset ();
            mem_item it = idle();
            it.rst = 1'b0;
            repeat (3) send(it);
            issue(idle());
        endtask:pulse_reset

        // Starts a group from an empty cache in the default privilege and translation state, with no access or walk that refills it.
        task clean_start ();
            defaults();
            sfence();
            pulse_reset();
            sfence();
        endtask:clean_start

        // Issues an instruction and resets the stage while the chosen busy state is active.
        task reset_while (int state, mem_item it);
            int n = 0;
            issue(it);
            do
            begin
                @(negedge vif.clk);
                if (n++ == HANG_CYCLES)
                    `uvm_fatal(get_type_name(), $sformatf("busy state %0d never became active", state))
            end
            while (vif.Busy[state] !== 1'b1);
            pulse_reset();
        endtask:reset_while

        // Loads enough other lines of the set of va to evict its line.
        task evict (x_t va);
            for (int k = 1; k <= ways; k++)
                issue(mem_op(va + x_t'('h2000 + k * stride), 0));
        endtask:evict

        // Runs every AMO operation and size once on a missing line and once on a present line.
        task amo_sizes ();
            amo_op_t     op;
            load_store_t sizes [$];
            x_t          va = x_t'('h3000);
            op = op.first();
            clean_start();
            sizes.push_back(W);
            if (FINAL_DATA_WIDTH == 64)
                sizes.push_back(D);
            do
            begin
                foreach (sizes[i])
                begin
                    if (op == AMO_SC)
                    begin
                        issue(atomic(AMO_LR, va, sizes[i]));
                        issue(high_rs2(atomic(AMO_SC, va, sizes[i])));
                        issue(atomic(AMO_LR, va, sizes[i]));
                        evict(va);
                        issue(high_rs2(atomic(AMO_SC, va, sizes[i])));
                    end
                    else
                    begin
                        issue(high_rs2(atomic(op, va, sizes[i])));
                        issue(high_rs2(atomic(op, va, sizes[i])));
                    end
                    va += x_t'(MIS_LINE_BYTES);
                end
                op = op.next();
            end
            while (op != op.first());
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_amo_sizes", UVM_LOW)
        endtask:amo_sizes

        // Runs AMOs that miss on a set full of dirty lines.
        task amo_miss ();
            x_t va = x_t'('h3000);
            clean_start();
            for (int k = 0; k < ways; k++)
                issue(mem_op(va + x_t'(k * stride), 1));
            issue(atomic(AMO_SWAP, va + x_t'(ways * stride)));
            issue(atomic(AMO_ADD, va + x_t'((ways + 1) * stride)));
            issue(mem_op(va, 0));
            issue(mem_op(va + x_t'(stride), 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_amo_miss", UVM_LOW)
        endtask:amo_miss

        // Checks that the reservation survives trapped instructions.
        task res_trap ();
            mem_item it;
            x_t      va = x_t'('h3000);
            clean_start();
            issue(atomic(AMO_LR, va));
            it = mem_op(va, 1);
            it.TrapPendingM = 1'b1;
            issue(it);
            it = fencei();
            it.TrapPendingM = 1'b1;
            issue(it);
            issue(atomic(AMO_SC, va));
            issue(mem_op(va, 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_res_trap", UVM_LOW)
        endtask:res_trap

        // Runs FENCE.I on dirty and clean caches with accesses waiting behind it.
        task fencei_order ();
            x_t va = x_t'('h3000);
            clean_start();
            for (int k = 0; k < 4; k++)
                issue(mem_op(va + x_t'(k * MIS_LINE_BYTES), 1));
            issue(fencei());
            issue(mem_op(va, 0));
            issue(mem_op(va, 1));
            issue(fencei());
            issue(fencei());
            issue(mem_op(va, 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_fencei_order", UVM_LOW)
        endtask:fencei_order

        // Changes a leaf entry and checks that the access after SFENCE.VMA uses the new one.
        task sfence_pte ();
            mem_item it;
            x_t      va = x_t'(8) << 12;
            clean_start();
            issue(mem_op(x_t'('h1000), 1));
            issue(mem_op(x_t'('h2000), 1));
            issue(pte_store(8, 1, 8'hC7));
            satp = VM;
            sfence();
            priv = SupervisorMode;
            issue(mem_op(va, 0));
            issue(pte_store(8, 2, 8'hC7));
            sfence();
            issue(mem_op(va, 0));
            issue(pte_store(8, 1, 8'hC7));
            it = idle();
            it.TLBFlush        = 1'b1;
            it.TLBFlushAnyAsid = 1'b1;
            it.TLBFlushVPN     = 8;
            issue(it);
            issue(mem_op(va, 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_sfence_pte", UVM_LOW)
        endtask:sfence_pte

        // Runs loads and stores in S and U mode on every leaf {U, X, R} with every SUM and MXR value.
        task perm ();
            int leaves [] = '{1, 2, 3, 5, 6, 7};
            clean_start();
            foreach (leaves[i])
            begin
                bit [2:0] uxr = 3'(leaves[i]);
                issue(pte_store(leaves[i], 1, {3'b110, uxr[2], uxr[1], uxr[0], uxr[0], 1'b1}));
            end
            satp = VM;
            sfence();
            for (int c = 0; c < 8; c++)
            begin
                sum  = c[2];
                mxr  = c[1];
                priv = c[0] ? UserMode : SupervisorMode;
                foreach (leaves[i])
                begin
                    issue(mem_op(x_t'(leaves[i]) << 12, 0));
                    issue(mem_op(x_t'(leaves[i]) << 12, 1));
                end
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_perm", UVM_LOW)
        endtask:perm

        // Runs data accesses over every PMP type, permission, lock and mode, then priority and partial matches.
        task pmp ();
            priv_mode_t modes [] = '{MachineMode, SupervisorMode, UserMode};
            logic [1:0] perms [] = '{2'b00, 2'b01, 2'b11};
            x_t         va = x_t'('h1000);
            clean_start();
            for (int a = 0; a < 4; a++)
                foreach (perms[p])
                    for (int l = 0; l < 2; l++)
                    begin
                        priv    = MachineMode;
                        cfg[0]  = {1'(l), 2'b00, 2'(a), 1'b0, perms[p]};
                        addr[0] = PMP_ADDR_W'((a == 1) ? ((va + 8) >> 2) : (va >> 2));
                        sfence();
                        foreach (modes[m])
                        begin
                            priv = modes[m];
                            issue(mem_op(va, 0));
                            issue(mem_op(va, 1));
                        end
                    end
            priv    = SupervisorMode;
            cfg[0]  = 8'h18;
            addr[0] = PMP_ADDR_W'(va >> 2);
            cfg[1]  = 8'h1f;
            addr[1] = '1;
            sfence();
            issue(mem_op(va, 0));
            issue(mem_op(va + 8, 0));
            cfg[0]  = 8'h00;
            cfg[1]  = 8'h0b;
            addr[1] = PMP_ADDR_W'((va + 8) >> 2);
            sfence();
            issue(mem_op(va - 4, 0));
            issue(mem_op(va, 1));
            issue(mem_op(va + 8, 1));
            priv = MachineMode;
            issue(mem_op(va - 4, 0));
            if (FINAL_DATA_WIDTH == 64)
            begin
                cfg[0]  = 8'h13;
                cfg[1]  = 8'h1f;
                addr[1] = '1;
                sfence();
                issue(mem_op(va, 0, D));
                priv = SupervisorMode;
                issue(mem_op(va, 1, D));
            end
            defaults();
            sfence();
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_pmp", UVM_LOW)
        endtask:pmp

        // Walks the page tables in S mode under each PMP entry type over the leaf PTE and checks the access faults.
        task pmp_walk ();
            logic [63:0] page = 64'(table_ppn(0)) << 12;
            logic [63:0] pte  = page + 64'(8 * PTE_BYTES);
            logic [63:0] top  = pte + 64'(PTE_BYTES);
            logic [63:0] napot = (page >> 2) | 64'h1ff;
            logic [63:0] ranges [$] = '{top >> 2, top >> 2, napot, napot, napot, napot, napot, 64'h1ff + (64'h1000 >> 2)};
            logic [7:0]  cfgs [$]   = '{8'h09, 8'h08, 8'h19, 8'h18, 8'h1c, 8'h99, 8'h98, 8'h1f};
            x_t          va = x_t'(8) << 12;
            clean_start();
            issue(pte_store(8, 1, 8'hC7));
            if (FINAL_DATA_WIDTH == 64)
            begin
                ranges.push_back((pte + 64'd4) >> 2);
                cfgs.push_back(8'h0b);
            end
            foreach (cfgs[i])
            begin
                priv    = MachineMode;
                satp    = VM;
                cfg[0]  = cfgs[i];
                addr[0] = PMP_ADDR_W'(ranges[i]);
                cfg[1]  = 8'h1f;
                if (cfgs[i] == 8'h1f)
                    cfg[1] = 8'h00;
                addr[1] = '1;
                sfence();
                priv = SupervisorMode;
                issue(mem_op(va, 0));
                issue(mem_op(va, 1));
            end
            defaults();
            sfence();
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_pmp_walk", UVM_LOW)
        endtask:pmp_walk

        // Resets the stage during a refill, a walk, an AMO write, an uncached beat, a FENCE.I and a split access.
        task reset_busy ();
            x_t va = x_t'('h4000);
            clean_start();
            issue(mem_op(va, 1));
            reset_while(0, mem_op(va + x_t'(MIS_LINE_BYTES), 0));
            issue(mem_op(va, 0));
            satp = VM;
            sfence();
            priv = SupervisorMode;
            sum  = 1;
            reset_while(1, mem_op('0, 0));
            clean_start();
            issue(mem_op(va, 0));
            reset_while(2, atomic(AMO_ADD, va));
            issue(mem_op(va, 0));
            reset_while(3, mem_op(x_t'(IO_BASE), 0));
            reset_while(3, mem_op(x_t'(IO_BASE), 1));
            reset_while(6, mem_op(x_t'(IO_BASE), 0));
            reset_while(6, mem_op(x_t'(IO_BASE), 1));
            issue(mem_op(x_t'(IO_BASE), 0));
            issue(mem_op(va, 1));
            reset_while(4, fencei());
            issue(mem_op(va, 0));
            reset_while(5, mem_op(va + x_t'(2 * MIS_LINE_BYTES - 2), 0));
            issue(atomic(AMO_LR, va));
            pulse_reset();
            issue(atomic(AMO_SC, va));
            issue(mem_op(va, 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_reset_busy", UVM_LOW)
        endtask:reset_busy

        // Answers uncached loads and stores with SLVERR and DECERR and expects an access fault.
        task uncached_error ();
            axi_resp_t resps [] = '{AXI_SLVERR, AXI_DECERR};
            mem_item   it;
            x_t        va = x_t'(IO_BASE);
            clean_start();
            foreach (resps[i])
            begin
                it = mem_op(va, 0);
                it.InjResp = resps[i];
                issue(it);
                it = mem_op(va, 1);
                it.InjResp = resps[i];
                issue(it);
                it.InjResp = AXI_OKAY;
                issue(it);
                issue(mem_op(va, 0));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_uncached_error", UVM_LOW)
        endtask:uncached_error

        // Runs plain accesses that start in RAM and end in the I/O page, which must fault and leave the RAM bytes unchanged.
        task region_end ();
            x_t          va = x_t'(IO_BASE);
            load_store_t sizes [$];
            sizes.push_back(W);
            if (FINAL_DATA_WIDTH == 64)
                sizes.push_back(D);
            clean_start();
            issue(mem_op(va - x_t'(PTE_BYTES), 1, sizes[$]));
            foreach (sizes[i])
            begin
                issue(mem_op(va - 2, 0, sizes[i]));
                issue(mem_op(va - 2, 1, sizes[i]));
                issue(mem_op(va - x_t'(PTE_BYTES), 0, sizes[$]));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_region_end", UVM_LOW)
        endtask:region_end

        // Runs SC at the reserved address and at other addresses of the reserved doubleword and line, which must fail.
        task res_granule ();
            x_t va = x_t'('h3000);
            clean_start();
            issue(atomic(AMO_LR, va));
            issue(atomic(AMO_SC, va + 4));
            issue(mem_op(va + 4, 0));
            issue(atomic(AMO_LR, va + 4));
            issue(atomic(AMO_SC, va));
            issue(mem_op(va, 0));
            issue(atomic(AMO_LR, va));
            issue(atomic(AMO_SC, va + 8));
            issue(mem_op(va + 8, 0));
            issue(atomic(AMO_LR, va));
            issue(atomic(AMO_LR, va + 8));
            issue(atomic(AMO_SC, va));
            issue(mem_op(va, 0));
            if (FINAL_DATA_WIDTH == 64)
            begin
                issue(atomic(AMO_LR, va));
                issue(atomic(AMO_SC, va, D));
                issue(mem_op(va, 0, D));
                issue(atomic(AMO_LR, va, D));
                issue(atomic(AMO_SC, va + 4));
                issue(mem_op(va, 0, D));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_res_granule", UVM_LOW)
        endtask:res_granule

        // Fails the whole refill of a load, store, LR, AMO and SC, then repeats the access without the error.
        task refill_error (axi_resp_t resp);
            mem_item it;
            x_t      va = x_t'('h3000);
            for (int k = 0; k < 5; k++)
            begin
                clean_start();
                // Selects the access whose refill fails.
                case (k)
                    0:       it = mem_op(va, 0);
                    1:       it = mem_op(va, 1);
                    2:       it = atomic(AMO_LR, va);
                    3:       it = atomic(AMO_ADD, va);
                    default: it = atomic(AMO_SC, va);
                endcase
                if (k == 4)
                begin
                    issue(atomic(AMO_LR, va));
                    evict(va);
                end
                issue(failing(it, resp));
                issue(mem_op(va, 0));
                issue(atomic(AMO_SC, va));
                issue(atomic(AMO_ADD, va));
                issue(mem_op(va, 0));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_refill_error", UVM_LOW)
        endtask:refill_error

        // Fails only the first or only the last beat of a refill that replaces a valid line, then checks every word of the replaced line.
        task refill_error_late (axi_resp_t resp);
            mem_item it;
            x_t      va    = x_t'('h3000);
            x_t      other = va + x_t'(ways * stride);
            x_t      last  = other + x_t'(MIS_LINE_BYTES - PTE_BYTES);
            for (int k = 0; k < 5; k++)
            begin
                clean_start();
                for (int w = 0; w < ways * CACHE_LINE_WORDS; w++)
                    issue(mem_op(va + x_t'((w / CACHE_LINE_WORDS) * stride + (w % CACHE_LINE_WORDS) * PTE_BYTES), 1));
                issue(fencei());
                // Selects the access to the other line.
                case (k)
                    0:       it = mem_op(other, 0);
                    1:       it = mem_op(other, 1);
                    2:       it = atomic(AMO_ADD, other);
                    3:       it = mem_op(last, 1);
                    default: it = atomic(AMO_ADD, last);
                endcase
                if (k < 3)
                    issue(failing(it, resp, 64'(last), 64'(last)));
                else
                    issue(failing(it, resp, 64'(other), 64'(other)));
                for (int w = 0; w < ways * CACHE_LINE_WORDS; w++)
                    issue(mem_op(va + x_t'((w / CACHE_LINE_WORDS) * stride + (w % CACHE_LINE_WORDS) * PTE_BYTES), 0));
                issue(mem_op(other, 1));
                issue(atomic(AMO_ADD, other));
                issue(mem_op(other, 0));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_refill_error_late", UVM_LOW)
        endtask:refill_error_late

        // Fails the low line, the high line and both lines of a load and a store that cross a line.
        task refill_error_split (axi_resp_t resp);
            x_t high = x_t'('h3000 + MIS_LINE_BYTES);
            x_t va   = high - x_t'(2);
            for (int k = 0; k < 6; k++)
            begin
                clean_start();
                // Selects the lines that fail.
                case (k / 2)
                    0:       issue(failing(mem_op(va, k[0]), resp, 64'(high) - 64'(MIS_LINE_BYTES), 64'(high) - 64'd1));
                    1:       issue(failing(mem_op(va, k[0]), resp, 64'(high), 64'(high) + 64'(MIS_LINE_BYTES - 1)));
                    default: issue(failing(mem_op(va, k[0]), resp));
                endcase
                issue(mem_op(va, 0));
                issue(mem_op(va, 1));
                issue(mem_op(va, 0));
            end
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_refill_error_split", UVM_LOW)
        endtask:refill_error_split

        // Repeats loads whose own word is good while another beat of the line fails, so random stalls cover the delivery.
        task refill_error_other (axi_resp_t resp);
            x_t first = x_t'('h3000);
            x_t last  = first + x_t'(MIS_LINE_BYTES - PTE_BYTES);
            clean_start();
            issue(mem_op(first, 1));
            issue(mem_op(last, 1));
            issue(fencei());
            for (int k = 0; k < 64; k++)
            begin
                evict(first);
                if (k[0])
                    issue(failing(mem_op(last, 0), resp, 64'(first), 64'(first)));
                else
                    issue(failing(mem_op(first, 0), resp, 64'(last), 64'(last)));
            end
            issue(mem_op(first, 0));
            issue(mem_op(last, 0));
            issue(idle());
            `uvm_info("DIRECTED", "DIRECTED mem_refill_error_other", UVM_LOW)
        endtask:refill_error_other

        // Fails the read of the root entry, of the leaf entry and of the data of a translated load and store.
        task walk_error (axi_resp_t resp);
            logic [63:0] lo, hi;
            x_t          va = x_t'(8) << 12;
            for (int k = 0; k < 6; k++)
            begin
                clean_start();
                issue(mem_op(x_t'('h1000), 1));
                issue(pte_store(8, 1, 8'hC7));
                issue(fencei());
                issue(idle());
                pulse_reset();
                // Selects the physical addresses that fail.
                case (k / 2)
                    0:       begin lo = '0; hi = '1; end
                    1:       begin lo = (64'(table_ppn(0)) << 12) + 64'(8 * PTE_BYTES); hi = lo; end
                    default: begin lo = 64'h1000; hi = lo; end
                endcase
                satp = VM;
                sfence(resp, lo, hi);
                priv = SupervisorMode;
                issue(failing(mem_op(va, k[0]), resp, lo, hi));
                issue(mem_op(va, 0));
                issue(mem_op(va, 1));
                issue(mem_op(va, 0));
            end
            clean_start();
            satp = VM;
            sfence(resp);
            repeat (100)
                issue(failing(idle(), resp));
            clean_start();
            `uvm_info("DIRECTED", "DIRECTED mem_walk_error", UVM_LOW)
        endtask:walk_error

        // Runs the directed groups of the default test.
        virtual task body ();
            axi_resp_t resps [] = '{AXI_SLVERR, AXI_DECERR};
            ways   = vif.CacheWays;
            stride = (CACHE_TOTAL_LINES / ways) * MIS_LINE_BYTES;
            amo_sizes();
            amo_miss();
            res_trap();
            fencei_order();
            sfence_pte();
            perm();
            pmp();
            pmp_walk();
            reset_busy();
            uncached_error();
            region_end();
            res_granule();
            repeat (4)
            begin
                foreach (resps[i])
                begin
                    refill_error(resps[i]);
                    refill_error_late(resps[i]);
                    refill_error_split(resps[i]);
                    refill_error_other(resps[i]);
                    walk_error(resps[i]);
                end
            end
        endtask:body

    endclass:mem_directed_seq

endpackage:mem_seq_pkg
