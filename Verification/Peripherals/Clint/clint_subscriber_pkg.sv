// Used by clint_env_pkg.
package clint_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import clint_item_pkg::*;
    import shared_pkg::*;

    // Used by clint_env as the coverage subscriber.
    class clint_subscriber extends uvm_subscriber #(clint_item);

        `uvm_component_param_utils(clint_subscriber)

        clint_item   sub_item;
        logic [63:0] prev_mtime;
        bit          prev_valid;
        bit          wrap;
        logic [15:0] prev_addr;
        int unsigned since_access = 2;
        int unsigned rtc_period;
        bit          prev_rtc = 1;

        covergroup cvr_grp();

            Rst_cg: coverpoint sub_item.rst { bins asserted = {0}; bins released = {1}; }

            Phase_cg: coverpoint {sub_item.PSel, sub_item.PEnable} iff(sub_item.rst)
            {
                bins idle   = {2'b00};
                bins setup  = {2'b10};
                bins access = {2'b11};
                ignore_bins penable_without_psel = {2'b01};
            }

            Reg_cg: coverpoint sub_item.PAddr iff(sub_item.rst && sub_item.PSel && sub_item.PEnable)
            {
                bins msip     = {16'h0000};
                bins cmp_lo   = {16'h4000};
                bins cmp_hi   = {16'h4004};
                bins time_lo  = {16'hBFF8};
                bins time_hi  = {16'hBFFC};
                bins gap_msip = {[16'h0004:16'h3FFC]};
                bins gap_cmp  = {[16'h4008:16'hBFF4]};
                bins gap_top  = {[16'hC000:16'hFFFC]};
                ignore_bins unaligned = {[16'h0000:16'hFFFF]} with ((item & 16'h0003) != 0);
            }

            Dir_cg: coverpoint sub_item.PWrite iff(sub_item.rst && sub_item.PSel && sub_item.PEnable)
            {
                bins read  = {0};
                bins write = {1};
            }

            RegDir_cx: cross Reg_cg, Dir_cg;

            Strb_cg: coverpoint sub_item.PStrb iff(sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PWrite)
            {
                bins none   = {4'h0};
                bins byte0  = {4'h1};
                bins byte1  = {4'h2};
                bins byte2  = {4'h4};
                bins byte3  = {4'h8};
                bins full   = {4'hF};
                bins mixed  = {4'h3, 4'h5, 4'h6, 4'h7, 4'h9, 4'hA, 4'hB, 4'hC, 4'hD, 4'hE};
            }

            RegStrb_cx: cross Reg_cg, Strb_cg
            {
                ignore_bins gaps = binsof(Reg_cg.gap_msip) || binsof(Reg_cg.gap_cmp) || binsof(Reg_cg.gap_top);
            }

            CmpHiData_cg: coverpoint sub_item.PWData iff(sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PWrite
                                                         && sub_item.PAddr == 16'h4004 && sub_item.PStrb == 4'hF)
            {
                bins zero  = {32'h0};
                bins ones  = {32'hFFFF_FFFF};
                bins other = default;
            }
            CmpLoData_cg: coverpoint sub_item.PWData iff(sub_item.rst && sub_item.PSel && sub_item.PEnable && sub_item.PWrite
                                                         && sub_item.PAddr == 16'h4000 && sub_item.PStrb == 4'hF)
            {
                bins zero  = {32'h0};
                bins ones  = {32'hFFFF_FFFF};
                bins other = default;
            }

            MTimerIrq_cg: coverpoint sub_item.MTimerIrq iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            MSoftIrq_cg:  coverpoint sub_item.MSoftIrq iff(sub_item.rst)  { bins lo = {0}; bins hi = {1}; }
            TimerEdge_cg: coverpoint sub_item.MTimerIrq iff(sub_item.rst)
            {
                bins rise = (0 => 1);
                bins fall = (1 => 0);
            }
            SoftEdge_cg:  coverpoint sub_item.MSoftIrq iff(sub_item.rst)
            {
                bins rise = (0 => 1);
                bins fall = (1 => 0);
            }

            Wrap_cg: coverpoint wrap { bins no_wrap = {0}; bins wrapped = {1}; }
            TimeHi_cg: coverpoint sub_item.MTime[63:32] iff(sub_item.rst)
            {
                bins zero  = {32'h0};
                bins ones  = {32'hFFFF_FFFF};
                bins other = default;
            }

        endgroup:cvr_grp

        covergroup pair_cg();

            Prev_cg: coverpoint prev_addr
            {
                bins msip    = {16'h0000};
                bins cmp_lo  = {16'h4000};
                bins cmp_hi  = {16'h4004};
                bins time_lo = {16'hBFF8};
                bins time_hi = {16'hBFFC};
            }
            Next_cg: coverpoint sub_item.PAddr
            {
                bins msip    = {16'h0000};
                bins cmp_lo  = {16'h4000};
                bins cmp_hi  = {16'h4004};
                bins time_lo = {16'hBFF8};
                bins time_hi = {16'hBFFC};
            }
            Pair_cx: cross Prev_cg, Next_cg;

        endgroup:pair_cg

        covergroup rtc_cg();

            RtcRatio_cg: coverpoint rtc_period { bins ratio[] = {4, 5, 100}; }

        endgroup:rtc_cg

        // Constructs the subscriber and its covergroups.
        function new (string name = "clint_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
            pair_cg = new();
            rtc_cg = new();
        endfunction

        // Samples the coverage of the item and tracks the previous time, access and rtc_i edge.
        virtual function void write (T t);
            sub_item = t;
            rtc_period++;
            if (t.rtc_i && !prev_rtc)
            begin
                rtc_cg.sample();
                rtc_period = 0;
            end
            prev_rtc = t.rtc_i;
            if (t.rst && t.PSel && t.PEnable)
            begin
                if (since_access == 1)
                    pair_cg.sample();
                prev_addr = t.PAddr;
                since_access = 0;
            end
            else
            begin
                since_access = t.rst ? since_access + 1 : 2;
            end
            wrap = prev_valid && t.rst && prev_mtime[31:0] == 32'hFFFF_FFFF && t.MTime[31:0] == 32'h0 &&
                   t.MTime[63:32] == prev_mtime[63:32] + 32'd1;
            cvr_grp.sample();
            prev_valid = t.rst;
            prev_mtime = t.MTime;
        endfunction

    endclass:clint_subscriber

endpackage:clint_subscriber_pkg
