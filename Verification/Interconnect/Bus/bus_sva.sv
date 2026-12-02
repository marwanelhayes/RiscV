// =============================================================================
// bus_sva.sv
// -----------------------------------------------------------------------------
// AXI to APB bridge rules beyond the protocol checkers (AXI_Assertions on every
// AXI port, APB_Assertions on every device port):
//   - at most one device is selected
//   - a burst beat (AxLEN != 0) or a read with no device never starts an APB
//     transfer: no PSel until the last R beat
// Bound by bus_top (and the SoC bench):
//   bind axi_apb_bridge bus_sva BusSva (.*);
// =============================================================================
import uvm_pkg::*;

module bus_sva
(
    input logic       clk,
    input logic       rst,
    input logic       PSelFinisher,
    input logic       PSelClint,
    input logic       PSelPlic,
    input logic       PSelUart,
    input logic [7:0] MARLen,
    input logic       MARValid,
    input logic       MARReady,
    input logic       MRReady,
    input logic       MRRValid,
    input logic       MRRLast
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    a_onehot_sel: assert property ($onehot0({PSelFinisher, PSelClint, PSelPlic, PSelUart}))
        else uvm_report_error("SVA_BUS", "more than one APB device selected");
    a_onehot_sel_cover: cover property ($onehot0({PSelFinisher, PSelClint, PSelPlic, PSelUart}));

    a_burst_no_apb: assert property (MARValid && MARReady && MARLen != 8'd0 |=>
                                     !(PSelFinisher || PSelClint || PSelPlic || PSelUart) until_with (MRRValid && MRReady && MRRLast))
        else uvm_report_error("SVA_BUS", "APB transfer started for a burst read");
    a_burst_no_apb_cover: cover property (MARValid && MARReady && MARLen != 8'd0 |=>
                                     !(PSelFinisher || PSelClint || PSelPlic || PSelUart) until_with (MRRValid && MRReady && MRRLast));

endmodule
