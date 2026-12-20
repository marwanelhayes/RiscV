// Used by writeback_env_pkg.
package writeback_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import writeback_item_pkg::*;
    import shared_pkg::*;

    // Used by writeback_env_pkg.
    class writeback_subscriber extends uvm_subscriber #(writeback_item);

        `uvm_component_utils(writeback_subscriber)


        writeback_item sub_item;

        covergroup cvr_grp();

            SelectorW_cg: coverpoint sub_item.SelectorW iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }

            PCSrcE_cg: coverpoint sub_item.PCSrcE iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            StallF_cg: coverpoint sub_item.StallF iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            TrapIsSet_cg: coverpoint sub_item.TrapIsSet iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            ALUOutW_cg: coverpoint sub_item.ALUOutW[$bits(sub_item.ALUOutW)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            ReadDataW_cg: coverpoint sub_item.ReadDataW[$bits(sub_item.ReadDataW)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            CsrOutW_cg: coverpoint sub_item.CsrOutW[$bits(sub_item.CsrOutW)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }

            Selector_x_Trap_cx: cross SelectorW_cg, TrapIsSet_cg;
            PCSrc_x_Stall_cx:   cross PCSrcE_cg, StallF_cg;

        endgroup:cvr_grp

        // Constructs the writeback_subscriber object and passes its name and parent to the base class.
        function new (string name = "writeback_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        // Samples the coverage group for each observed item.
        virtual function void write (T t);
            sub_item = t;
            cvr_grp.sample();
        endfunction

    endclass:writeback_subscriber

endpackage: writeback_subscriber_pkg
