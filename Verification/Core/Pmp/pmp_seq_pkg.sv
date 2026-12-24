// Used by pmp_test_pkg.
package pmp_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import pmp_item_pkg::*;

    // Used by pmp_test_pkg.
    class pmp_seq extends base_seq #(pmp_item);

        `uvm_object_utils(pmp_seq)

        // Constructs the pmp_seq object and passes its name to the base class.
        function new (string name = "pmp_seq");
            super.new(name);
            num_items = 2000;
        endfunction:new

        // Randomizes the PMP address and configuration fields of one item.
        virtual function bit randomize_item ();
            logic [PMP_ADDR_W-1:0] base, mask;
            int trailing, pick;
            if (!item.randomize())
                return 0;
            base = item.PAddr[PMP_PA_W-1:2];
            foreach (item.PmpAddr[i])
            begin
                item.PmpAddr[i] = base + $urandom_range(0, 15);
                if (item.PmpCfg[i][4:3] == 3)
                begin
                    trailing = $urandom_range(0, PMP_ADDR_W);
                    mask = (PMP_ADDR_W'(1) << trailing) - 1'b1;
                    item.PmpAddr[i] = (item.PmpAddr[i] & ~(mask << 1)) | mask;
                end
            end
            pick = $urandom_range(0, PMP_ENTRIES-1);
            base = item.PmpAddr[pick];
            if (item.PmpCfg[pick][4:3] == 1)
                base = (pick == 0) ? '0 : item.PmpAddr[pick-1];
            else if (item.PmpCfg[pick][4:3] == 3)
                base &= base + 1'b1;
            item.PAddr[PMP_PA_W-1:2] = PMP_ADDR_W'(base + $urandom_range(0, 4) - 2);
            if (int'(item.PAddr[11:2]) + int'(item.ExtraGrains) > 1023)
                item.ExtraGrains = 2'(1023 - int'(item.PAddr[11:2]));
            return 1;
        endfunction:randomize_item

        // Randomizes one PMP entry with the given address, mode and access kind, then sends it.
        task send_case (int idx, int a, bit locked, int kind, priv_mode_t mode, bit partial_hit);
            logic [PMP_ADDR_W-1:0] g;
            start_item(item);
            if (!item.randomize())
                `uvm_fatal(get_type_name(), "Cannot randomize PMP entry")
            g = item.PAddr[PMP_PA_W-1:2];
            g[1:0] = 0;
            item.PAddr[PMP_PA_W-1:2] = g;
            item.Mode = mode;
            item.IsFetch = kind == 2;
            item.IsStore = kind == 1;
            if (item.IsFetch)
                item.ExtraGrains = 2'(partial_hit);
            else if (partial_hit)
                item.ExtraGrains = 2'd2;
            else
                item.ExtraGrains = 2'($urandom_range(0, a != 2));
            if (item.IsFetch && partial_hit && a == 3)
                item.PAddr[PMP_PA_W-1:2] = g + 1'b1;
            foreach (item.PmpCfg[i])
                item.PmpCfg[i][4:3] = 0;
            if (idx >= 0)
            begin
                item.PmpCfg[idx][7] = locked;
                item.PmpCfg[idx][4:3] = a;
                // Lays out the PMP address registers for the selected address-matching case.
                case (a)
                    1:
                    begin
                        if (idx != 0)
                            item.PmpAddr[idx-1] = g;
                        item.PmpAddr[idx] = g + (partial_hit ? 1 : 2);
                        if (partial_hit && idx != 0 && $urandom_range(0, 1))
                        begin
                            item.PmpAddr[idx-1] = g + 1;
                            item.PmpAddr[idx] = g + 2;
                        end
                    end
                    2: item.PmpAddr[idx] = g + (partial_hit && $urandom_range(0, 1));
                    3: item.PmpAddr[idx] = g;
                endcase
                if (idx < PMP_ENTRIES-1)
                begin
                    item.PmpCfg[idx+1] = {1'b1, 2'b00, 2'b11, ~item.PmpCfg[idx][2:0]};
                    item.PmpCfg[idx+1][1] &= item.PmpCfg[idx+1][0];
                    item.PmpAddr[idx+1] = '1;
                end
            end
            finish_item(item);
        endtask:send_case

        // Sends one load with every entry off at a given grain and size.
        task send_top (logic [PMP_PA_W-1:0] at, logic [1:0] grains, priv_mode_t mode);
            start_item(item);
            if (!item.randomize())
                `uvm_fatal(get_type_name(), "Cannot randomize PMP entry")
            item.PAddr = at;
            item.ExtraGrains = grains;
            item.Mode = mode;
            item.IsFetch = 0;
            item.IsStore = 0;
            foreach (item.PmpCfg[i])
                item.PmpCfg[i] = '0;
            finish_item(item);
        endtask:send_top

        // Sends the PMP cases once for every privilege mode.
        virtual task body ();
            priv_mode_t mode;
            super.body();
            mode = mode.first();
            repeat (mode.num())
            begin
                for (int kind = 0; kind < 3; kind++)
                begin
                    send_case(-1, 0, 0, kind, mode, 0);
                    for (int i = 0; i < PMP_ENTRIES; i++)
                        for (int a = 1; a <= 3; a++)
                            for (int lock_bit = 0; lock_bit <= 1; lock_bit++)
                            begin
                                send_case(i, a, lock_bit, kind, mode, 0);
                                send_case(i, a, lock_bit, kind, mode, 1);
                            end
                end
                mode = mode.next();
            end
            `uvm_info("DIRECTED", "DIRECTED pmp_case_sweep", UVM_LOW)
            for (int grains = 1; grains <= 2; grains++)
            begin
                send_top('1, 2'(grains), MachineMode);
                send_top('1, 2'(grains), SupervisorMode);
                send_top('0, 2'd0, MachineMode);
            end
            `uvm_info("DIRECTED", "DIRECTED pmp_top_carry", UVM_LOW)
        endtask:body

    endclass:pmp_seq

endpackage:pmp_seq_pkg
