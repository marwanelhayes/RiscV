// Used by plic_env_pkg.
package plic_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import plic_item_pkg::*;

    typedef enum
    {
        R_PRIO_WR, R_PRIO_RD, R_PENDING_RD, R_PENDING_WR,
        R_EN_WR_M, R_EN_WR_S, R_EN_RD_M, R_EN_RD_S,
        R_THR_WR_M, R_THR_WR_S, R_THR_RD_M, R_THR_RD_S,
        R_CLAIM_M, R_CLAIM_S, R_COMPLETE_M, R_COMPLETE_S,
        R_UNMAPPED_RD, R_UNMAPPED_WR
    } reg_class_t;

    // Used by plic_env_pkg as the subscriber parameter of plic_env.
    class plic_subscriber extends uvm_subscriber #(plic_item);

        `uvm_component_utils(plic_subscriber)

        plic_item   sub_item;
        reg_class_t cls;
        int         line_id;

        // Classifies a register access by its offset and direction.
        function reg_class_t classify (bit [PLIC_OFF_W-1:0] a, bit wr);
            bit [PLIC_OFF_W-1:0] w = {a[PLIC_OFF_W-1:2], 2'b00};
            if (w >= 26'h4 && w <= 26'h7C)
                return wr ? R_PRIO_WR : R_PRIO_RD;
            if (w == 26'h001000)
                return wr ? R_PENDING_WR : R_PENDING_RD;
            if (w == 26'h002000)
                return wr ? R_EN_WR_M : R_EN_RD_M;
            if (w == 26'h002080)
                return wr ? R_EN_WR_S : R_EN_RD_S;
            if (w == 26'h200000)
                return wr ? R_THR_WR_M : R_THR_RD_M;
            if (w == 26'h201000)
                return wr ? R_THR_WR_S : R_THR_RD_S;
            if (w == 26'h200004)
                return wr ? R_COMPLETE_M : R_CLAIM_M;
            if (w == 26'h201004)
                return wr ? R_COMPLETE_S : R_CLAIM_S;
            return wr ? R_UNMAPPED_WR : R_UNMAPPED_RD;
        endfunction:classify

        covergroup cvr_grp();

            Rst_cg: coverpoint sub_item.rst { bins in_reset = {0}; bins normal = {1}; }

            Reg_cg: coverpoint cls iff (sub_item.rst && sub_item.PSel && sub_item.PEnable)
            {
                bins prio_wr = {R_PRIO_WR};       bins prio_rd = {R_PRIO_RD};
                bins pending_rd = {R_PENDING_RD}; bins pending_wr = {R_PENDING_WR};
                bins en_wr_m = {R_EN_WR_M};       bins en_wr_s = {R_EN_WR_S};
                bins en_rd_m = {R_EN_RD_M};       bins en_rd_s = {R_EN_RD_S};
                bins thr_wr_m = {R_THR_WR_M};     bins thr_wr_s = {R_THR_WR_S};
                bins thr_rd_m = {R_THR_RD_M};     bins thr_rd_s = {R_THR_RD_S};
                bins claim_m = {R_CLAIM_M};       bins claim_s = {R_CLAIM_S};
                bins complete_m = {R_COMPLETE_M}; bins complete_s = {R_COMPLETE_S};
                bins unmapped_rd = {R_UNMAPPED_RD}; bins unmapped_wr = {R_UNMAPPED_WR};
            }

            PrioSrc_cg: coverpoint sub_item.PAddr[6:2] iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && (cls == R_PRIO_WR || cls == R_PRIO_RD))
            {
                bins first = {1};
                bins inner = {[2:30]};
                bins last  = {PLIC_SOURCES};
            }

            PrioVal_cg: coverpoint sub_item.PWData[PLIC_PRIO_W-1:0] iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PStrb[0] && (cls == R_PRIO_WR))
            {
                bins val[] = {[0:2**PLIC_PRIO_W-1]};
            }
            ThrVal_cg: coverpoint sub_item.PWData[PLIC_PRIO_W-1:0] iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PStrb[0] && (cls inside {R_THR_WR_M, R_THR_WR_S}))
            {
                bins val[] = {[0:2**PLIC_PRIO_W-1]};
            }

            Strb_cg: coverpoint sub_item.PStrb iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PWrite)
            {
                bins none    = {4'h0};
                bins partial = {[4'h1:4'hE]};
                bins full    = {4'hF};
            }

            CompleteId_cg: coverpoint sub_item.PWData[4:0] iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && (cls inside {R_COMPLETE_M, R_COMPLETE_S}))
            {
                bins zero  = {0};
                bins valid = {[1:PLIC_SOURCES-1]};
                bins top   = {PLIC_SOURCES};
            }

            CompleteHigh_cg: coverpoint (sub_item.PWData[31:5] != '0) iff (sub_item.rst && sub_item.PSel && sub_item.PEnable && (cls inside {R_COMPLETE_M, R_COMPLETE_S}))
            {
                bins clear = {0};
                bins set   = {1};
            }

            Lines_cg: coverpoint $countones(sub_item.IrqSources) iff (sub_item.rst)
            {
                bins none = {0};
                bins one  = {1};
                bins many = {[2:PLIC_SOURCES]};
            }

            Phase_cg: coverpoint {sub_item.PSel, sub_item.PEnable} iff (sub_item.rst)
            {
                bins idle   = {2'b00};
                bins setup  = {2'b10};
                bins access = {2'b11};
            }

        endgroup:cvr_grp

        covergroup line_cg();
            Line_cg: coverpoint line_id { bins src[] = {[1:PLIC_SOURCES]}; }
        endgroup:line_cg

        // Creates the subscriber with its UVM name and parent and its coverage groups.
        function new (string name = "plic_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
            line_cg = new();
        endfunction:new

        // Classifies each PLIC item and samples the coverage groups.
        virtual function void write (T t);
            sub_item = t;
            cls = classify(t.PAddr, t.PWrite);
            cvr_grp.sample();
            if (t.rst)
                for (int i = 1; i <= PLIC_SOURCES; i++)
                    if (t.IrqSources[i])
                    begin
                        line_id = i;
                        line_cg.sample();
                    end
        endfunction:write

    endclass:plic_subscriber

endpackage:plic_subscriber_pkg
