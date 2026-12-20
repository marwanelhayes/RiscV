// Used by uart_env_pkg.
package uart_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_env_pkg as the subscriber parameter of uart_env.
    class uart_subscriber extends uvm_subscriber #(uart_item);

        `uvm_component_utils(uart_subscriber)

        uart_item sub_item;

        covergroup apb_grp ();
            Reg_cg: coverpoint sub_item.PAddr[2:0] iff(sub_item.rst && sub_item.PAddr[7:3] == 0) { bins r[] = {[0:7]}; }
            Dir_cg: coverpoint sub_item.PWrite iff(sub_item.rst) { bins read = {0}; bins write = {1}; }
            Reg_x_Dir_cx: cross Reg_cg, Dir_cg;
            Window_cg: coverpoint (sub_item.PAddr[7:3] != 0) iff(sub_item.rst) { bins in_window = {0}; bins out_window = {1}; }
            Window_x_Dir_cx: cross Window_cg, Dir_cg;
            Strobe_cg: coverpoint sub_item.PStrb iff(sub_item.rst && sub_item.PWrite)
            {
                bins none = {4'h0};
                bins lane0 = {4'h1};
                bins lane1 = {4'h2};
                bins lane2 = {4'h4};
                bins lane3 = {4'h8};
                bins full = {4'hF};
                bins multi = {4'h3, 4'h5, 4'h6, 4'h7, 4'h9, 4'hA, 4'hB, 4'hC, 4'hD, 4'hE};
            }
            Dlab_cg: coverpoint sub_item.Dlab iff(sub_item.rst) { bins off = {0}; bins on = {1}; }
            Bank_cg: coverpoint sub_item.PAddr[2:0] iff(sub_item.rst && sub_item.PAddr[7:3] == 0) { bins r0 = {0}; bins r1 = {1}; }
            Banked_cx: cross Dlab_cg, Bank_cg, Dir_cg;
            Iir_cg: coverpoint sub_item.PRData[23:16] iff(sub_item.rst && !sub_item.PWrite && sub_item.PAddr[7:0] == 8'd2)
            {
                bins none = {8'h01};
                bins thre = {8'h02};
                bins rx = {8'h04};
                bins fifo_none = {8'hC1};
                bins fifo_thre = {8'hC2};
                bins fifo_rx = {8'hC4};
            }
            Lsr_cg: coverpoint sub_item.PRData[15:8] iff(sub_item.rst && !sub_item.PWrite && sub_item.PAddr[7:0] == 8'd5)
            {
                bins dr_clear = {8'h60};
                bins dr_set = {8'h61};
            }
            Msr_cg: coverpoint sub_item.PRData[23:16] iff(sub_item.rst && !sub_item.PWrite && sub_item.PAddr[7:0] == 8'd6) { bins cts_dsr_dcd = {8'hB0}; }
            RbrRead_cg: coverpoint int'(sub_item.RxCount) iff(sub_item.rst && !sub_item.PWrite && sub_item.PAddr[7:0] == 8'd0 && !sub_item.Dlab)
            {
                bins empty = {0};
                bins one = {1};
                bins mid = {[2:UART_RX_DEPTH-1]};
                bins full = {UART_RX_DEPTH};
            }
            ThrByte_cg: coverpoint sub_item.PWData[7:0] iff(sub_item.rst && sub_item.PWrite && sub_item.PAddr[7:0] == 8'd0 && sub_item.PStrb[0] && !sub_item.Dlab)
            {
                bins zero = {8'h00};
                bins ctrl = {[8'h01:8'h1F]};
                bins ascii = {[8'h20:8'h7E]};
                bins high = {[8'h7F:8'hFF]};
            }
            ThrePend_cg: coverpoint sub_item.ThrePending iff(sub_item.rst && sub_item.PWrite && sub_item.PAddr[7:0] == 8'd0 && sub_item.PStrb[0] && !sub_item.Dlab)
            {
                bins idle = {0};
                bins pending = {1};
            }
            IerValue_cg: coverpoint sub_item.PWData[11:8] iff(sub_item.rst && sub_item.PWrite && sub_item.PAddr[7:0] == 8'd1 && sub_item.PStrb[1] && !sub_item.Dlab) { bins v[] = {[0:15]}; }
            EtbeiEdge_cg: coverpoint (sub_item.PWData[9] && !sub_item.Ier[1]) iff(sub_item.rst && sub_item.PWrite && sub_item.PAddr[7:0] == 8'd1 && sub_item.PStrb[1] && !sub_item.Dlab)
            {
                bins no_rise = {0};
                bins rise = {1};
            }
            FcrEnable_cg: coverpoint sub_item.PWData[16] iff(sub_item.rst && sub_item.PWrite && sub_item.PAddr[7:0] == 8'd2 && sub_item.PStrb[2]) { bins off = {0}; bins on = {1}; }
        endgroup:apb_grp

        covergroup rx_grp with function sample (int count, bit pop);
            Count_cg: coverpoint count
            {
                bins empty = {0};
                bins one = {1};
                bins mid = {[2:UART_RX_DEPTH-2]};
                bins nearfull = {UART_RX_DEPTH-1};
                bins full = {UART_RX_DEPTH};
            }
            Pop_cg: coverpoint pop { bins no = {0}; bins yes = {1}; }
            Count_x_Pop_cx: cross Count_cg, Pop_cg
            {
                ignore_bins empty_pop = binsof(Count_cg.empty) && binsof(Pop_cg.yes);
            }
        endgroup:rx_grp

        covergroup state_grp with function sample (bit rst, bit irq, bit rx_int, bit thre_int);
            Reset_cg: coverpoint rst { bins asserted = {0}; bins released = {1}; }
            Irq_cg: coverpoint irq iff(rst) { bins low = {0}; bins high = {1}; }
            Cause_cg: coverpoint {rx_int, thre_int} iff(rst)
            {
                bins none = {2'b00};
                bins thre_only = {2'b01};
                bins rx_only = {2'b10};
                bins both = {2'b11};
            }
        endgroup:state_grp

        // Creates the subscriber with its UVM name and parent and its coverage groups.
        function new (string name = "uart_subscriber", uvm_component parent = null);
            super.new(name, parent);
            apb_grp = new();
            rx_grp = new();
            state_grp = new();
        endfunction:new

        // Classifies each UART item and samples the APB and RX coverage groups.
        virtual function void write (uart_item t);
            bit access, pop, rx_int, thre_int;
            sub_item = t;
            access = t.PSel && t.PEnable;
            rx_int = t.Ier[0] && (t.RxCount != 0);
            thre_int = t.Ier[1] && t.ThrePending;
            if(t.rst && access)
                apb_grp.sample();
            if(t.rst && t.RxValid)
            begin
                pop = access && !t.PWrite && (t.PAddr == 8'd0) && !t.Dlab && (t.RxCount != 0);
                rx_grp.sample(int'(t.RxCount), pop);
            end
            state_grp.sample(t.rst, t.Irq, rx_int, thre_int);
        endfunction:write

    endclass:uart_subscriber

endpackage:uart_subscriber_pkg
