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

endpackage:hazard_seq_pkg
