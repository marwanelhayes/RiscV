// Used by hazard_test_pkg.
package hazard_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import hazard_item_pkg::*;

    // Used by hazard_test_pkg.
    class hazard_seq extends base_seq #(hazard_item);

        `uvm_object_utils(hazard_seq)

        // Constructs the hazard_seq object and passes its name to the base class.
        function new (string name = "hazard_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:hazard_seq

    // Used by hazard_test_pkg.
    class hazard_directed_seq extends base_seq #(hazard_item);

        `uvm_object_utils(hazard_directed_seq)

        // Constructs the hazard_directed_seq object and passes its name to the base class.
        function new (string name = "hazard_directed_seq");
            super.new(name);
            num_items = 20000;
        endfunction:new

        // Randomizes one item with register choices that favour hazards.
        virtual function bit randomize_item ();
            return item.randomize() with {
                Rs1E  inside {ra, sp, gp};
                Rs2E  inside {ra, sp, gp};
                RdM   inside {ra, sp, gp};
                RdW   inside {ra, sp, gp};
                Rs1FE inside {f1, f2, f3};
                Rs2FE inside {f1, f2, f3};
                RdFM  inside {f1, f2, f3};
                RdFW  inside {f1, f2, f3};
                Rs3FE inside {f1, f2, f3};
                RdFE  inside {f1, f2, f3};
                Rs1FD inside {f1, f2, f3};
                Rs2FD inside {f1, f2, f3};
                Rs3FD inside {f1, f2, f3};
            };
        endfunction:randomize_item

    endclass:hazard_directed_seq

    // Used by hazard_test_pkg.
    class hazard_boundary_seq extends base_seq #(hazard_item);

        `uvm_object_utils(hazard_boundary_seq)

        // Constructs the hazard_boundary_seq object and passes its name to the base class.
        function new (string name = "hazard_boundary_seq");
            super.new(name);
        endfunction:new

        // Creates an item with no producer, no stall request and no redirect.
        function void idle ();
            item = hazard_item::type_id::create("item");
            item.Rs1E  = zero;
            item.Rs2E  = zero;
            item.RdE   = zero;
            item.Rs1D  = zero;
            item.Rs2D  = zero;
            item.RdM   = zero;
            item.RdW   = zero;
            item.RdFM  = f0;
            item.RdFW  = f0;
            item.Rs1FE = f0;
            item.Rs2FE = f0;
            item.Rs3FE = f0;
            item.RdFE  = f0;
            item.Rs1FD = f0;
            item.Rs2FD = f0;
            item.Rs3FD = f0;
            {item.RegWriteM, item.RegWriteW, item.FPURegWriteM, item.FPURegWriteW, item.FpLoadE, item.FpReadsD} = '0;
            {item.PCSrcE, item.TrapIsSet, item.TrapTakenM, item.SerializeM, item.FenceIFlush} = '0;
            {item.FPUValidE, item.FPUDoneE, item.WfiStallE, item.FenceIBusyM, item.PTWBusy, item.ITLBWaitF} = '0;
            {item.ICacheHit, item.DCacheHit} = '1;
            item.SelectorE = ALUToReg;
        endfunction:idle

        // Sends the prepared item to the sequencer.
        task send ();
            start_item(item);
            finish_item(item);
        endtask:send

        // Sends every write-enable combination with all producers and consumers on the lowest, a low and the highest register.
        task forward ();
            gpr_t regs [3];
            regs = '{zero, ra, gpr_t'(31)};
            foreach (regs[i])
                for (int en = 0; en < 16; en++)
                begin
                    idle();
                    item.Rs1E  = regs[i];
                    item.Rs2E  = regs[i];
                    item.RdM   = regs[i];
                    item.RdW   = regs[i];
                    item.Rs1FE = fpr_t'(regs[i]);
                    item.Rs2FE = fpr_t'(regs[i]);
                    item.Rs3FE = fpr_t'(regs[i]);
                    item.RdFM  = fpr_t'(regs[i]);
                    item.RdFW  = fpr_t'(regs[i]);
                    {item.FPURegWriteW, item.FPURegWriteM, item.RegWriteW, item.RegWriteM} = 4'(en);
                    send();
                end
            `uvm_info("DIRECTED", "DIRECTED hazard_forward", UVM_LOW)
        endtask:forward

        // Sends loads in execute against each decode source match, with execute free and held.
        task load_use ();
            gpr_t regs [3];
            regs = '{zero, ra, gpr_t'(31)};
            foreach (regs[i])
                for (int k = 0; k < 16; k++)
                begin
                    idle();
                    item.RdE       = regs[i];
                    item.Rs1D      = sp;
                    item.Rs2D      = sp;
                    if (k[0])
                        item.Rs1D  = regs[i];
                    if (k[1])
                        item.Rs2D  = regs[i];
                    if (k[2])
                        item.SelectorE = MemToReg;
                    item.FPUValidE = k[3];
                    send();
                end
            foreach (regs[i])
                for (int k = 0; k < 16; k++)
                begin
                    idle();
                    item.FpLoadE  = 1'b1;
                    item.FpReadsD = k[3];
                    item.RdFE     = fpr_t'(regs[i]);
                    item.Rs1FD    = f1;
                    item.Rs2FD    = f1;
                    item.Rs3FD    = f1;
                    if (k[0])
                        item.Rs1FD = fpr_t'(regs[i]);
                    if (k[1])
                        item.Rs2FD = fpr_t'(regs[i]);
                    if (k[2])
                        item.Rs3FD = fpr_t'(regs[i]);
                    send();
                end
            `uvm_info("DIRECTED", "DIRECTED hazard_load_use", UVM_LOW)
        endtask:load_use

        // Sends each legal redirect over a pending load-use hazard, and trap and serialize over an execute wait.
        task flush ();
            for (int req = 0; req < 4; req++)
                for (int wait_kind = 0; wait_kind < 4; wait_kind++)
                begin
                    if (req >= 2 && wait_kind != 0)
                        continue;
                    idle();
                    item.SelectorE = MemToReg;
                    item.RdE       = ra;
                    item.Rs1D      = ra;
                    // Adds the selected request to the load-use pair.
                    case (req)
                        0:
                        begin
                            item.TrapIsSet  = 1'b1;
                            item.TrapTakenM = 1'b1;
                        end
                        1: item.SerializeM  = 1'b1;
                        2: item.PCSrcE      = 1'b1;
                        default: item.FenceIFlush = 1'b1;
                    endcase
                    item.FPUValidE = (wait_kind == 1) || (wait_kind == 3);
                    item.FPUDoneE  = (wait_kind == 3);
                    item.WfiStallE = (wait_kind == 2);
                    send();
                end
            idle();
            item.SerializeM = 1'b1;
            item.PCSrcE     = 1'b1;
            send();
            `uvm_info("DIRECTED", "DIRECTED hazard_flush", UVM_LOW)
        endtask:flush

        // Runs the named boundary groups in order.
        virtual task body ();
            forward();
            load_use();
            flush();
        endtask:body

    endclass:hazard_boundary_seq

endpackage:hazard_seq_pkg
