// Used by pmp_env_pkg.
package pmp_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import pmp_item_pkg::*;
    import riscv_iss_pkg::riscv_iss;

    // Used by pmp_env_pkg.
    class pmp_predictor extends base_predictor #(pmp_item);

        `uvm_component_utils(pmp_predictor)

        riscv_iss iss;

        // Constructs the pmp_predictor object and passes its name and parent to the base class.
        function new (string name = "pmp_predictor", uvm_component parent = null);
            super.new(name, parent);
            iss = new();
        endfunction:new

        // Computes the expected decision for one observed item and sends it to the scoreboard.
        virtual function void write (T t);
            pmp_item expected;
            if (!$cast(expected, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone PMP transaction")
            iss.pmpcfg = t.PmpCfg;
            iss.pmpaddr = t.PmpAddr;
            expected.Allow = iss.pmp_ok({t.PAddr[PMP_PA_W-1:2], 2'b00}, 4 * (int'(t.ExtraGrains) + 1), t.IsFetch ? 2 : int'(t.IsStore), t.Mode);
            exp_port.write(expected);
        endfunction:write

    endclass:pmp_predictor

endpackage:pmp_predictor_pkg
