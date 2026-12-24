// Used by csr_block_env_pkg and csr_test_pkg.
package csr_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import irq_item_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_vseq as the random operations.
    class csr_seq extends base_seq #(csr_item);

        `uvm_object_utils(csr_seq)

        // Constructs the CSR sequence and sets its item count.
        function new (string name = "csr_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        int unsigned count;
        // Randomizes one CSR item for the current phase of the 80-step schedule.
        virtual function bit randomize_item ();
            int unsigned phase = count % 80;
            bit to_u = (count++ / 80) % 2;
            if(phase >= 56)
                return item.randomize();
            if(phase == 0)
                return item.randomize() with { rst == 1; Commit == 1; ExcValid == 1; ExcCause == EcallM; };
            if(phase < 7)
            begin
                csr_index_t idx = (phase == 1) ? mstatus : (phase == 2) ? mie : (phase == 3) ? mideleg :
                                  (phase == 4) ? mip : (phase == 5) ? mcounteren : mstatus;
                if(phase == 6)
                    return item.randomize() with { rst == 1; Commit == 1; ExcValid == 0; mret == 1; };
                return item.randomize() with { rst == 1; Commit == 1; ExcValid == 0; CsrAccess == 1; raw_csr == 0;
                                               CsrOperation == csrrw;
                                               CsrIndex == idx;
                                               (phase == 1) -> CsrIn[12:11] == (to_u ? 2'b00 : 2'b01); };
            end
            if($urandom_range(0, 4) == 0)
                return item.randomize() with { rst == 1; ExcValid == 1; };
            if($urandom_range(0, 5) == 0)
                return item.randomize() with { rst == 1; ExcValid == 0; Wfi == 1; };
            if($urandom_range(0, 15) == 0)
                return item.randomize() with { rst == 1; ExcValid == 0; SfenceVma == 1; };
            return item.randomize() with {
                rst == 1;
                ExcValid == 0;
                to_u -> CsrIndex inside {fflags, frm, fcsr, satp, cycle, instret, time_csr, cycleh, instreth, timeh_csr};
                !to_u -> CsrIndex inside {fflags, frm, fcsr, sstatus, sie, stvec, scounteren, sscratch, sepc, scause, stval, sip, satp,
                                          cycle, instret, time_csr, cycleh, instreth, timeh_csr};
            };
        endfunction:randomize_item

    endclass:csr_seq

    // Used by csr_block_env and the CSR virtual sequences: one handle per active agent.
    class csr_vsequencer extends uvm_sequencer;

        `uvm_component_utils(csr_vsequencer)

        // Constructs the virtual sequencer.
        function new (string name = "csr_vsequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_sequencer #(csr_item) csr_sqr;
        uvm_sequencer #(irq_item) irq_sqr;

    endclass:csr_vsequencer

    // Used by csr_test as the main sequence: random operations beside random interrupt lines.
    class csr_vseq extends uvm_sequence;

        `uvm_object_utils(csr_vseq)
        `uvm_declare_p_sequencer(csr_vsequencer)

        // Constructs the virtual sequence.
        function new (string name = "csr_vseq");
            super.new(name);
        endfunction:new

        bit ops_done;

        // Drives short pulses and levels on the four core lines until the operations are done.
        task interrupts ();
            irq_item it;
            while(!ops_done)
            begin
                it = irq_item::type_id::create("it");
                it.DelayProb.constraint_mode(0);
                it.HoldProb.constraint_mode(0);
                start_item(it, -1, p_sequencer.irq_sqr);
                if(!it.randomize() with {Lines[31:4] == '0; Delay dist {0:=2, [1:6]:/3}; Hold dist {0:=1, 1:=6, [2:4]:/2};})
                    `uvm_error(get_type_name(), "Interrupt randomization failed")
                finish_item(it);
            end
        endtask:interrupts

        // Runs both streams and ends when the operations are done.
        virtual task body ();
            csr_seq ops = csr_seq::type_id::create("ops");
            fork
                begin
                    ops.start(p_sequencer.csr_sqr, this);
                    ops_done = 1;
                end
                interrupts();
            join
        endtask:body

    endclass:csr_vseq

    // Used by csr_test after the main sequence: the directed operations, which start with every interrupt line low.
    class csr_directed_vseq extends uvm_sequence;

        `uvm_object_utils(csr_directed_vseq)
        `uvm_declare_p_sequencer(csr_vsequencer)

        localparam int XL = FINAL_DATA_WIDTH;
        typedef logic [XL-1:0] x_t;

        // Constructs the directed virtual sequence.
        function new (string name = "csr_directed_vseq");
            super.new(name);
        endfunction:new

        // Returns a committed item with no operation and a non-zero fault address.
        function csr_item idle_item ();
            csr_item it = csr_item::type_id::create("it");
            it.rst = 1'b1;
            it.Commit = 1'b1;
            it.CsrOperation = csrrw;
            it.Rs = zero;
            it.ExcValid = 1'b0;
            it.ExcCause = '0;
            it.mret = 1'b0;
            it.sret = 1'b0;
            it.PC = x_t'('h200);
            it.Address = '1;
            it.CsrAccess = 1'b0;
            it.CsrIn = '0;
            it.Wfi = 1'b0;
            it.SfenceVma = 1'b0;
            it.SfenceAsid = '0;
            it.FpRegWrite = 1'b0;
            it.FpFlagsRaw = '0;
            it.FpFlags = fflags_t'(5'b0);
            it.MTime = '0;
            it.CsrIndex = mstatus;
            return it;
        endfunction:idle_item

        // Sends one item to the driver.
        task send (csr_item it);
            start_item(it, -1, p_sequencer.csr_sqr);
            finish_item(it);
        endtask:send

        // Applies one cycle of reset.
        task do_reset ();
            csr_item it = idle_item();
            it.rst = 1'b0;
            it.Commit = 1'b0;
            send(it);
        endtask:do_reset

        // Writes a CSR with CSRRW.
        task wr_csr (csr_index_t idx, x_t value);
            csr_item it = idle_item();
            it.CsrAccess = 1'b1;
            it.CsrIndex = idx;
            it.CsrIn = value;
            send(it);
        endtask:wr_csr

        // Reads a CSR with CSRRS and x0, so nothing is written.
        task rd_csr (csr_index_t idx);
            csr_item it = idle_item();
            it.CsrAccess = 1'b1;
            it.CsrOperation = csrrs;
            it.CsrIndex = idx;
            send(it);
        endtask:rd_csr

        // Executes MRET or SRET.
        task do_xret (bit is_sret);
            csr_item it = idle_item();
            it.mret = !is_sret;
            it.sret = is_sret;
            send(it);
        endtask:do_xret

        // Raises an exception with the given cause.
        task do_trap (logic [4:0] cause);
            csr_item it = idle_item();
            it.ExcValid = 1'b1;
            it.ExcCause = cause;
            send(it);
        endtask:do_trap

        // Goes from M mode to the given mode with the given other mstatus bits.
        task enter_mode (priv_mode_t mode, x_t bits);
            wr_csr(mstatus, bits | (x_t'(mode) << 11));
            if(mode != MachineMode)
                do_xret(1'b0);
        endtask:enter_mode

        // Returns the address CSR of a PMP entry.
        function csr_index_t addr_csr (int entry);
            return csr_index_t'(pmpaddr0 + entry);
        endfunction:addr_csr

        // Returns the configuration CSR that holds a PMP entry.
        function csr_index_t cfg_csr (int entry);
            return csr_index_t'(pmpcfg0 + (entry - entry % (XL/8)) / 4);
        endfunction:cfg_csr

        // Writes the configuration byte of one entry and zero to its register neighbours.
        task wr_cfg (int entry, logic [7:0] value);
            wr_csr(cfg_csr(entry), x_t'(value) << (8 * (entry % (XL/8))));
        endtask:wr_cfg

        // Writes every PMP entry, reads it back, then tries writes that a stall or a lower mode must block.
        task pmp_exports ();
            x_t cfg;
            csr_item it;
            do_reset();
            for(int i = 0; i < PMP_ENTRIES; i++)
                wr_csr(addr_csr(i), x_t'(64'h5A5A_5A5A_5A5A_5A5F >> i));
            for(int first = 0; first < PMP_ENTRIES; first += XL/8)
            begin
                for(int k = 0; k < XL/8; k++)
                    cfg[8*k +: 8] = {3'b000, 2'(first+k), 3'b001};
                wr_csr(cfg_csr(first), cfg);
            end
            for(int i = 0; i < PMP_ENTRIES; i++)
            begin
                rd_csr(addr_csr(i));
                rd_csr(cfg_csr(i));
            end
            it = idle_item();
            it.Commit = 1'b0;
            it.CsrAccess = 1'b1;
            it.CsrIndex = addr_csr(0);
            send(it);
            enter_mode(SupervisorMode, '0);
            wr_csr(addr_csr(0), '0);
            enter_mode(UserMode, '0);
            wr_csr(cfg_csr(0), '0);
            do_reset();
            `uvm_info("DIRECTED", "DIRECTED csr_pmp_exports", UVM_LOW)
        endtask:pmp_exports

        // Writes every trailing-one length, zero, all ones and an isolated high bit to every address entry.
        task pmp_napot ();
            do_reset();
            for(int i = 0; i < PMP_ENTRIES; i++)
            begin
                for(int n = 0; n <= PMP_ADDR_W; n++)
                    wr_csr(addr_csr(i), x_t'((64'd1 << n) - 64'd1));
                for(int n = 0; n < PMP_ADDR_W; n++)
                    wr_csr(addr_csr(i), x_t'(~(64'd1 << n)));
                wr_csr(addr_csr(i), x_t'(64'd1 << (PMP_ADDR_W-1)));
            end
            `uvm_info("DIRECTED", "DIRECTED csr_pmp_napot", UVM_LOW)
        endtask:pmp_napot

        // Checks for every entry that its own lock and a locked TOR successor block writes, and nothing else does.
        task pmp_lock ();
            for(int i = 0; i < PMP_ENTRIES; i++)
            begin
                do_reset();
                wr_csr(addr_csr(i), x_t'('h100 + i));
                wr_cfg(i, 8'h99);
                wr_csr(addr_csr(i), '1);
                wr_cfg(i, 8'h07);
                rd_csr(addr_csr(i));
                rd_csr(cfg_csr(i));
                if(i > 0)
                begin
                    wr_csr(addr_csr(i-1), x_t'('h150));
                    do_reset();
                    wr_cfg(i, 8'h0F);
                    wr_csr(addr_csr(i-1), x_t'('h200));
                    wr_cfg(i, 8'h8F);
                    wr_csr(addr_csr(i-1), '1);
                    wr_csr(addr_csr(i), '1);
                    wr_cfg(i-1, 8'h01);
                    rd_csr(addr_csr(i-1));
                end
                if(i > 1)
                    wr_csr(addr_csr(i-2), x_t'('h300));
            end
            do_reset();
            `uvm_info("DIRECTED", "DIRECTED csr_pmp_lock", UVM_LOW)
        endtask:pmp_lock

        // Writes reserved and legalised configuration values to every entry and probes the granularity.
        task pmp_warl ();
            logic [7:0] values[$];
            values = '{8'h02, 8'h06, 8'h60, 8'h7F, 8'h12, 8'h17, 8'h00};
            do_reset();
            foreach(values[v])
                for(int first = 0; first < PMP_ENTRIES; first += XL/8)
                begin
                    wr_csr(cfg_csr(first), {XL/8{values[v]}});
                    rd_csr(cfg_csr(first));
                end
            for(int i = 0; i < PMP_ENTRIES; i++)
            begin
                wr_csr(addr_csr(i), '1);
                rd_csr(addr_csr(i));
            end
            wr_csr(csr_index_t'(pmpcfg0 + 1), '1);
            do_reset();
            for(int first = 0; first < PMP_ENTRIES; first += XL/8)
            begin
                wr_csr(cfg_csr(first), {XL/8{8'hE2}});
                wr_csr(cfg_csr(first), {XL/8{8'h1F}});
                rd_csr(cfg_csr(first));
            end
            do_reset();
            `uvm_info("DIRECTED", "DIRECTED csr_pmp_warl", UVM_LOW)
        endtask:pmp_warl

        // Raises illegal-instruction traps into M and S with non-zero trap values already stored.
        task illegal_tval ();
            priv_mode_t modes[$];
            csr_index_t targets[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            targets = '{csr_index_t'(12'h7C0), csr_index_t'(12'h1FF), mhartid};
            foreach(modes[i])
                foreach(targets[j])
                begin
                    do_reset();
                    wr_csr(medeleg, x_t'(1) << 2);
                    wr_csr(mtval, '1);
                    wr_csr(stval, '1);
                    enter_mode(modes[i], '0);
                    wr_csr(targets[j], '1);
                    rd_csr(stval);
                end
            `uvm_info("DIRECTED", "DIRECTED csr_illegal_tval", UVM_LOW)
        endtask:illegal_tval

        // Reads mconfigptr from M, S and U, writes it from M and reads it again.
        task mconfigptr_access ();
            priv_mode_t modes[$];
            modes = '{MachineMode, SupervisorMode, UserMode};
            foreach(modes[i])
            begin
                do_reset();
                enter_mode(modes[i], '0);
                rd_csr(mconfigptr);
            end
            do_reset();
            wr_csr(mconfigptr, '1);
            rd_csr(mconfigptr);
            `uvm_info("DIRECTED", "DIRECTED csr_mconfigptr", UVM_LOW)
        endtask:mconfigptr_access

        // Presents a CSR write together with an exception and reads the CSR back.
        task trap_blocks_write ();
            csr_index_t targets[$];
            csr_item it;
            targets = '{mstatus, mscratch, mtvec, mie, mideleg, medeleg, mcounteren, satp, sscratch, stvec,
                        fcsr, minstret, pmpcfg0, csr_index_t'(pmpaddr0 + 1)};
            do_reset();
            wr_csr(mstatus, x_t'('h2000));
            foreach(targets[i])
            begin
                it = idle_item();
                it.CsrAccess = 1'b1;
                it.CsrIndex = targets[i];
                it.CsrIn = '1;
                it.ExcValid = 1'b1;
                it.ExcCause = 5'd3;
                send(it);
                rd_csr(targets[i]);
            end
            `uvm_info("DIRECTED", "DIRECTED csr_trap_blocks_write", UVM_LOW)
        endtask:trap_blocks_write

        // Executes MRET and SRET in every mode with TSR clear and set.
        task xret_mode ();
            priv_mode_t modes[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            for(int tsr = 0; tsr < 2; tsr++)
                foreach(modes[i])
                    for(int is_sret = 0; is_sret < 2; is_sret++)
                    begin
                        do_reset();
                        wr_csr(mtval, '1);
                        enter_mode(modes[i], x_t'(tsr) << 22);
                        do_xret(is_sret[0]);
                    end
            `uvm_info("DIRECTED", "DIRECTED csr_xret_mode", UVM_LOW)
        endtask:xret_mode

        // Reads each counter in every mode with only its own enable bit, or all but that bit, set.
        task counteren ();
            priv_mode_t modes[$];
            csr_index_t counters[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            counters = '{cycle, time_csr, instret};
            foreach(counters[c])
                foreach(modes[i])
                    for(int on = 0; on < 4; on++)
                    begin
                        do_reset();
                        wr_csr(mcounteren, x_t'(on[0] ? 3'(1 << c) : ~3'(1 << c)));
                        wr_csr(scounteren, x_t'(on[1] ? 3'(1 << c) : ~3'(1 << c)));
                        enter_mode(modes[i], '0);
                        rd_csr(counters[c]);
                    end
            `uvm_info("DIRECTED", "DIRECTED csr_counteren", UVM_LOW)
        endtask:counteren

        // Delegates load and store misaligned exceptions from U and S, reads the trap CSRs and returns.
        task misaligned_deleg ();
            priv_mode_t modes[$];
            logic [4:0] causes[$];
            modes = '{UserMode, SupervisorMode};
            causes = '{5'd4, 5'd6};
            foreach(modes[i])
                foreach(causes[c])
                begin
                    do_reset();
                    wr_csr(medeleg, (x_t'(1) << 4) | (x_t'(1) << 6));
                    wr_csr(stvec, x_t'('h100));
                    enter_mode(modes[i], '0);
                    do_trap(causes[c]);
                    rd_csr(scause);
                    rd_csr(stval);
                    rd_csr(sepc);
                    do_xret(1'b1);
                end
            `uvm_info("DIRECTED", "DIRECTED csr_misaligned_deleg", UVM_LOW)
        endtask:misaligned_deleg

        // Raises every exception cause but the reserved ones from each mode with every delegation bit set.
        task trap_causes ();
            priv_mode_t modes[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            foreach(modes[i])
                for(int c = 0; c < 16; c++)
                    if(c != 14)
                    begin
                        do_reset();
                        wr_csr(medeleg, '1);
                        wr_csr(stvec, x_t'('h100));
                        enter_mode(modes[i], '0);
                        do_trap(5'(c));
                    end
            foreach(modes[i])
            begin
                do_reset();
                wr_csr(medeleg, '1);
                enter_mode(modes[i], '0);
                do_trap(5'd24);
            end
            `uvm_info("DIRECTED", "DIRECTED csr_trap_causes", UVM_LOW)
        endtask:trap_causes

        // Accrues every mix of FP register write and flags from every FS value, with and without a trap.
        task fs_dirty ();
            csr_item it;
            for(int fs = 0; fs < 4; fs++)
                for(int cause = 0; cause < 4; cause++)
                    for(int trap = 0; trap < 2; trap++)
                    begin
                        do_reset();
                        wr_csr(mstatus, x_t'(fs) << 13);
                        it = idle_item();
                        it.FpRegWrite = cause[0];
                        it.FpFlagsRaw = 5'(cause[1]);
                        it.FpFlags = fflags_t'(it.FpFlagsRaw);
                        it.ExcValid = trap[0];
                        it.ExcCause = 5'd3;
                        send(it);
                        rd_csr(mstatus);
                    end
            `uvm_info("DIRECTED", "DIRECTED csr_fs_dirty", UVM_LOW)
        endtask:fs_dirty

        // Sets STCE and TM in every mix, writes mip in M and reads stimecmp from each mode below and above the compare.
        task sstc ();
            priv_mode_t modes[$];
            csr_item it;
            modes = '{UserMode, SupervisorMode, MachineMode};
            for(int on = 0; on < 4; on++)
                foreach(modes[i])
                begin
                    do_reset();
                    if(XL == 64)
                        wr_csr(menvcfg, x_t'(on[0]) << (XL-1));
                    else
                        wr_csr(menvcfgh, x_t'(on[0]) << (XL-1));
                    wr_csr(mcounteren, x_t'(on[1]) << 1);
                    wr_csr(stimecmp, x_t'('h1000));
                    if(XL == 32)
                        wr_csr(stimecmph, '0);
                    wr_csr(mip, x_t'(1) << 5);
                    rd_csr(mip);
                    wr_csr(mip, '0);
                    rd_csr(mip);
                    it = idle_item();
                    it.MTime = 64'h2000;
                    send(it);
                    enter_mode(modes[i], '0);
                    rd_csr(stimecmp);
                end
            `uvm_info("DIRECTED", "DIRECTED csr_sstc", UVM_LOW)
        endtask:sstc

        // Applies all six CSR operations to every named index and to one index outside the named set.
        task all_ops ();
            csr_t ops[$];
            csr_index_t indices[$];
            csr_index_t idx;
            csr_item it;
            ops = '{csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci};
            idx = idx.first();
            do
            begin
                indices.push_back(idx);
                idx = idx.next();
            end
            while(idx != idx.first());
            indices.push_back(csr_index_t'(12'h7C0));
            foreach(indices[i])
            begin
                do_reset();
                foreach(ops[o])
                begin
                    it = idle_item();
                    it.CsrAccess = 1'b1;
                    it.CsrOperation = ops[o];
                    it.CsrIndex = indices[i];
                    send(it);
                end
            end
            `uvm_info("DIRECTED", "DIRECTED csr_all_ops", UVM_LOW)
        endtask:all_ops

        // Drives the four interrupt lines to a level that holds until the next change.
        task set_lines (logic [3:0] lines);
            irq_item it = irq_item::type_id::create("it");
            csr_item idle = idle_item();
            idle.Commit = 1'b0;
            send(idle);
            it.Lines = 32'(lines);
            start_item(it, -1, p_sequencer.irq_sqr);
            finish_item(it);
        endtask:set_lines

        // Executes WFI in every mode with TW clear and set, woken by each enabled line or by none.
        task wfi_wake ();
            priv_mode_t modes[$];
            logic [3:0] lines[$];
            x_t enables[$];
            csr_item it;
            modes = '{UserMode, SupervisorMode, MachineMode};
            lines = '{4'b0000, 4'b0100, 4'b0001, 4'b0010};
            enables = '{x_t'(0), x_t'(1) << 11, x_t'(1) << 3, x_t'(1) << 7};
            foreach(modes[i])
                for(int tw = 0; tw < 2; tw++)
                    foreach(lines[w])
                    begin
                        do_reset();
                        wr_csr(mie, enables[w]);
                        enter_mode(modes[i], x_t'(tw) << 21);
                        set_lines(lines[w]);
                        it = idle_item();
                        it.Wfi = 1'b1;
                        send(it);
                        set_lines('0);
                    end
            do_reset();
            `uvm_info("DIRECTED", "DIRECTED csr_wfi_wake", UVM_LOW)
        endtask:wfi_wake

        // Reads an H-level number from each mode and the counter range edges, and writes every satp MODE value from S.
        task unsupported ();
            priv_mode_t modes[$];
            logic [11:0] indices[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            indices = '{12'hB20, 12'hB82, 12'hB83, 12'hB9F, 12'hBA0};
            foreach(modes[i])
            begin
                do_reset();
                enter_mode(modes[i], '0);
                rd_csr(csr_index_t'(12'h200));
            end
            foreach(indices[i])
            begin
                do_reset();
                rd_csr(csr_index_t'(indices[i]));
            end
            for(int m = 0; m < 16; m++)
            begin
                do_reset();
                enter_mode(SupervisorMode, '0);
                wr_csr(satp, x_t'(64'(m) << 60));
            end
            `uvm_info("DIRECTED", "DIRECTED csr_unsupported", UVM_LOW)
        endtask:unsupported

        // Reads every unimplemented hpmcounter and debug CSR in every mode, then writes and reads every mhpm CSR in M.
        task hpm_sweep ();
            priv_mode_t modes[$];
            logic [11:0] user[$];
            logic [11:0] machine[$];
            modes = '{UserMode, SupervisorMode, MachineMode};
            user = '{12'hC03, 12'hC83};
            machine = '{12'h323, 12'hB03, 12'hB83};
            foreach(modes[i])
            begin
                do_reset();
                wr_csr(mcounteren, '1);
                wr_csr(scounteren, '1);
                foreach(user[u])
                    for(int k = 0; k < 29; k++)
                    begin
                        enter_mode(modes[i], '0);
                        rd_csr(csr_index_t'(user[u] + 12'(k)));
                    end
            end
            do_reset();
            foreach(machine[m])
                for(int k = 0; k < 29; k++)
                begin
                    wr_csr(csr_index_t'(machine[m] + 12'(k)), '1);
                    rd_csr(csr_index_t'(machine[m] + 12'(k)));
                end
            for(int k = 0; k < 16; k++)
                rd_csr(csr_index_t'(12'h7B0 + 12'(k)));
            `uvm_info("DIRECTED", "DIRECTED csr_hpm_sweep", UVM_LOW)
        endtask:hpm_sweep

        // Clears the interrupt lines, runs every directed group and ends on an item that commits nothing.
        virtual task body ();
            csr_item it;
            irq_item low = irq_item::type_id::create("low");
            low.Lines = '0;
            start_item(low, -1, p_sequencer.irq_sqr);
            finish_item(low);
            pmp_exports();
            pmp_napot();
            pmp_lock();
            pmp_warl();
            illegal_tval();
            mconfigptr_access();
            trap_blocks_write();
            xret_mode();
            counteren();
            misaligned_deleg();
            trap_causes();
            fs_dirty();
            sstc();
            all_ops();
            unsupported();
            hpm_sweep();
            wfi_wake();
            it = idle_item();
            it.Commit = 1'b0;
            send(it);
        endtask:body

    endclass:csr_directed_vseq

endpackage:csr_seq_pkg
