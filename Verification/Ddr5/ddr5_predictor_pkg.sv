// Used by ddr5_env_pkg.
package ddr5_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import axi_item_pkg::*;
    import apb_item_pkg::*;
    import ddr5_tb_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_mem_pkg::*;
    import ddr5_reg_pkg::*;

    `uvm_analysis_imp_decl(_axi)
    `uvm_analysis_imp_decl(_apb)

    // Used by ddr5_predictor to hold one read until every write that overlaps it is known.
    class ddr5_read_rec;

        axi_item     x;
        bit [7:0]    cand [bit [30:0]][$];
        bit          waiting [int unsigned];
        bit          ended;

    endclass:ddr5_read_rec

    // Used by ddr5_env: turns AXI and APB traffic into expected responses, data, registers and 32-byte blocks.
    class ddr5_predictor extends base_predictor #(ddr5_item);

        `uvm_component_utils(ddr5_predictor)

        // Constructs the predictor.
        function new (string name = "ddr5_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_analysis_imp_axi #(axi_item, ddr5_predictor) axi_imp;
        uvm_analysis_imp_apb #(apb_item, ddr5_predictor) apb_imp;

        ddr5_mem       mem;
        ddr5_reg_model regs;

        bit            refab;
        bit            ready;
        int unsigned   accepted [int unsigned];
        axi_item       open_w [int unsigned];
        ddr5_read_rec  reads [int unsigned];
        int unsigned   wblocks;

        // Creates the input ports and the models.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            axi_imp = new("axi_imp", this);
            apb_imp = new("apb_imp", this);
            mem = new();
            regs = new();
        endfunction:build_phase

        // Follows the reset and the first refresh of the port, which decide whether an address was accepted before Ready.
        virtual function void write (ddr5_item t);
            if (t.kind == DI_RESET)
            begin
                foreach (open_w[u])
                begin
                    mem.forget(open_w[u]);
                end
                open_w.delete();
                reads.delete();
                accepted.delete();
                regs.reset();
                refab = 0;
                ready = 0;
                wblocks = 0;
            end
            else if (t.kind == DI_CMD && t.cmd == DDR5_REF)
                refab = 1;
        endfunction:write

        // Predicts the answer of one register transfer.
        virtual function void write_apb (apb_item a);
            ddr5_item e;
            e = ddr5_item::type_id::create("e");
            e.kind = DI_REG;
            e.apb = a;
            e.cyc = ddr5_cycle();
            regs.access(a.PWrite, a.PAddr[11:0], a.PWData, a.PStrb, e.exp_err, e.exp_data);
            if (!a.PWrite && a.PAddr[11:0] == R_STATUS && a.PRData[0] === 1'b1)
                ready = 1;
            exp_port.write(e);
        endfunction:write_apb

        // Follows one event of an AXI access.
        virtual function void write_axi (axi_item x);
            // Selects the step of the access.
            case (x.ev)
                AXI_ADDR:
                begin
                    accepted[x.uid] = ready ? 2 : (refab ? 1 : 0);
                    if (x.write)
                        open_w[x.uid] = x;
                    else
                        start_read(x);
                end
                AXI_RESP: commit(x);
                default:
                begin
                    if (!x.write && reads.exists(x.uid))
                    begin
                        reads[x.uid].x = x;
                        reads[x.uid].ended = 1;
                        foreach (open_w[u])
                        begin
                            reads[x.uid].waiting[u] = 1;
                        end
                        flush_reads();
                    end
                end
            endcase
        endfunction:write_axi

        // Returns whether the transaction must answer with an error: burst type, size, or an address before Ready.
        function bit refused (axi_item x);
            if (int'(x.burst) == 3 || int'(x.size) > $clog2(AXI_DB))
                return 1;
            if (accepted[x.uid] == 0)
                return 1;
            if (accepted[x.uid] == 2)
                return 0;
            return x.resp[0] == AXI_SLVERR;
        endfunction:refused

        // Records the values that each byte of a new read can return.
        function void start_read (axi_item x);
            ddr5_read_rec r;
            bit [30:0] base;
            int lo;
            int hi;
            r = new();
            r.x = x;
            if (int'(x.size) <= $clog2(AXI_DB))
            begin
                for (int n = 0; n <= x.len; n++)
                begin
                    ddr5_mem::span(x, n, base, lo, hi);
                    for (int l = lo; l <= hi; l++)
                    begin
                        if (mem.data.exists(base + 31'(l)) && !r.cand.exists(base + 31'(l)))
                            r.cand[base + 31'(l)].push_back(mem.data[base + 31'(l)]);
                    end
                end
            end
            reads[x.uid] = r;
        endfunction:start_read

        // Publishes one expected WRITE block when at least one of its strobes is set.
        function void emit_block (bit [25:0] block, bit [31:0] mask, bit [255:0] data);
            ddr5_item e;
            if (mask == '0)
                return;
            e = ddr5_item::type_id::create("e");
            e.kind = DI_WBLOCK;
            e.block = block;
            e.mask = mask;
            e.data = data;
            wblocks++;
            exp_port.write(e);
        endfunction:emit_block

        // Takes a write at its response: one block for each run of beats in one block, then the bytes into the memory.
        function void commit (axi_item x);
            ddr5_item e;
            bit ref_it;
            bit have;
            bit [25:0] block;
            bit [31:0] mask;
            bit [255:0] data;
            bit [30:0] base;
            int lo;
            int hi;
            int unsigned pushed;
            ref_it = refused(x);
            pushed = 0;
            foreach (ddr5_write_times[i])
            begin
                if (ddr5_write_times[i] < ddr5_ps())
                    pushed++;
            end
            if (!ref_it)
            begin
                have = 0;
                for (int n = 0; n < x.wdata.size() && n <= x.len; n++)
                begin
                    ddr5_mem::span(x, n, base, lo, hi);
                    if (have && base[30:5] != block)
                    begin
                        emit_block(block, mask, data);
                        have = 0;
                    end
                    if (!have)
                    begin
                        have = 1;
                        block = base[30:5];
                        mask = '0;
                        data = '0;
                    end
                    for (int l = lo; l <= hi; l++)
                    begin
                        if (x.wstrb[n][l])
                        begin
                            mask[int'(base[4:0]) + l] = 1'b1;
                            data[8*(int'(base[4:0]) + l) +: 8] = x.wdata[n][8*l +: 8];
                            mem.data[base + 31'(l)] = x.wdata[n][8*l +: 8];
                            foreach (reads[k])
                            begin
                                if (reads[k].cand.exists(base + 31'(l)))
                                    reads[k].cand[base + 31'(l)].push_back(x.wdata[n][8*l +: 8]);
                            end
                        end
                    end
                end
                if (have)
                    emit_block(block, mask, data);
            end
            e = ddr5_item::type_id::create("e");
            e.kind = DI_BRESP;
            e.axi = x;
            e.exp_resp = ref_it ? 2'b10 : 2'b00;
            e.pushed = pushed;
            e.blocks = wblocks;
            exp_port.write(e);
            open_w.delete(x.uid);
            foreach (reads[k])
            begin
                reads[k].waiting.delete(x.uid);
            end
            flush_reads();
        endfunction:commit

        // Publishes every ended read that waits for no write.
        function void flush_reads ();
            int unsigned ready_uids [$];
            foreach (reads[k])
            begin
                if (reads[k].ended && reads[k].waiting.num() == 0)
                    ready_uids.push_back(k);
            end
            foreach (ready_uids[i])
            begin
                finish_read(reads[ready_uids[i]]);
                reads.delete(ready_uids[i]);
            end
        endfunction:flush_reads

        // Publishes the expected response, data and blocks of one read.
        function void finish_read (ddr5_read_rec r);
            ddr5_item e;
            ddr5_item b;
            bit ref_it;
            bit have;
            bit [25:0] last;
            bit [30:0] base;
            int lo;
            int hi;
            axi_item x;
            x = r.x;
            ref_it = refused(x);
            e = ddr5_item::type_id::create("e");
            e.kind = DI_READ;
            e.axi = x;
            e.exp_resp = ref_it ? 2'b10 : 2'b00;
            have = 0;
            if (!ref_it)
            begin
                for (int n = 0; n <= x.len; n++)
                begin
                    ddr5_mem::span(x, n, base, lo, hi);
                    if (!have || base[30:5] != last)
                    begin
                        have = 1;
                        last = base[30:5];
                        b = ddr5_item::type_id::create("b");
                        b.kind = DI_RBLOCK;
                        b.block = last;
                        exp_port.write(b);
                    end
                    for (int l = lo; l <= hi; l++)
                    begin
                        if (r.cand.exists(base + 31'(l)))
                        begin
                            bit [7:0] values [$];
                            bit [255:0] allowed;
                            values = r.cand[base + 31'(l)];
                            allowed = '0;
                            foreach (values[i])
                            begin
                                allowed[values[i]] = 1'b1;
                            end
                            e.ok_vals[n * 32 + l] = allowed;
                        end
                    end
                end
            end
            exp_port.write(e);
        endfunction:finish_read

    endclass:ddr5_predictor

endpackage:ddr5_predictor_pkg
