// =============================================================================
// pmp_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Predict the access permission from the ISS using the observed CSR contents.
// =============================================================================
package pmp_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import pmp_item_pkg::*;
    import riscv_iss_pkg::riscv_iss;

    class pmp_predictor extends base_predictor #(pmp_item);

        `uvm_component_utils(pmp_predictor)

        riscv_iss iss;

        function new (string name = "pmp_predictor", uvm_component parent = null);
            super.new(name, parent);
            iss = new();
        endfunction:new

        virtual function void write (T t);
            pmp_item expected;
            if (!$cast(expected, t.clone()))
                `uvm_fatal(get_type_name(), "Failed to clone PMP transaction")
            iss.pmpcfg = t.PmpCfg;
            iss.pmpaddr = t.PmpAddr;
            // The access spans ExtraGrains+1 four-byte granules (Priv §3.7.1.3)
            expected.Allow = iss.pmp_ok(t.PAddr, 4 * (int'(t.ExtraGrains) + 1), t.IsFetch ? 2 : int'(t.IsStore), t.Mode);
            exp_port.write(expected);
        endfunction:write

    endclass:pmp_predictor

endpackage:pmp_predictor_pkg
