// Used by csr_test_pkg.
package csr_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import csr_item_pkg::*;

    // Used by csr_test as the sequence type.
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

endpackage:csr_seq_pkg
