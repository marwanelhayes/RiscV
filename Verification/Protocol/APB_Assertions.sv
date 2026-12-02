// =============================================================================
// APB_Assertions.sv
// -----------------------------------------------------------------------------
// AMBA APB4 (IHI 0024) master-side protocol rules on one device port:
//   - setup -> access: a cycle with PSel and no PEnable is followed by PSel and PEnable
//   - PEnable only in the cycle after a setup phase (it never rises on its own)
//   - one access per transfer: PEnable drops the cycle after PReady
//   - address, direction, write data and strobes stable from setup through the access
//   - a read drives PStrb low (APB4 PSTRB rule)
//   - no X on the control signals while selected
//
// Bound on every bridge -> device port (B7 W4, bus_top; the SoC bench later):
//   bind axi_apb_bridge APB_Assertions #(.OFF_W(OFF_W)) ApbUart
//       (.clk, .rst, .PSelAny(|{PSelFinisher, PSelClint, PSelPlic, PSelUart}), .PSel(PSelUart), .PEnable, .PWrite, .PAddr, .PWData, .PStrb, .PReady(PReadyUart), .PSlvErr(PSlvErrUart));
// Every a_* has a matching *_cover.
// =============================================================================
import uvm_pkg::*;

module APB_Assertions
#(
    parameter int OFF_W = 26
)
(
    input  logic             clk,
    input  logic             rst,           // active low
    input  logic             PSel,          // this device
    input  logic             PSelAny,       // any device on the shared bus (PEnable is shared)
    input  logic             PEnable,
    input  logic             PWrite,
    input  logic [OFF_W-1:0] PAddr,
    input  logic [31:0]      PWData,
    input  logic [3:0]       PStrb,
    input  logic             PReady,
    input  logic             PSlvErr
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    // PENABLE is shared by all devices: it needs some PSEL, and this device's access phase is PSel && PEnable
    a_enable_needs_sel: assert property (PEnable |-> PSelAny)
        else uvm_report_error("SVA_APB", "PEnable without PSel");
    a_enable_needs_sel_cover: cover property (PEnable |-> PSelAny);

    a_setup_then_access: assert property (PSel && !PEnable |=> PSel && PEnable)
        else uvm_report_error("SVA_APB", "setup phase not followed by an access phase");
    a_setup_then_access_cover: cover property (PSel && !PEnable |=> PSel && PEnable);

    a_enable_after_setup: assert property ($rose(PSel && PEnable) |-> $past(PSel && !PEnable))
        else uvm_report_error("SVA_APB", "PEnable rose without a preceding setup phase");
    a_enable_after_setup_cover: cover property ($rose(PSel && PEnable) |-> $past(PSel && !PEnable));

    a_one_access: assert property (PSel && PEnable && PReady |=> !PEnable)
        else uvm_report_error("SVA_APB", "PEnable stayed high after the access completed");
    a_one_access_cover: cover property (PSel && PEnable && PReady |=> !PEnable);

    a_stable_setup: assert property (PSel && !PEnable |=> $stable({PAddr, PWrite, PWData, PStrb}))
        else uvm_report_error("SVA_APB", "address or control changed between setup and access");
    a_stable_setup_cover: cover property (PSel && !PEnable |=> $stable({PAddr, PWrite, PWData, PStrb}));

    a_stable_wait: assert property (PSel && PEnable && !PReady |=> PSel && PEnable && $stable({PAddr, PWrite, PWData, PStrb}))
        else uvm_report_error("SVA_APB", "access dropped or changed while PReady was low");
    a_stable_wait_cover: cover property (PSel && PEnable && !PReady |=> PSel && PEnable && $stable({PAddr, PWrite, PWData, PStrb}));

    a_read_strb_low: assert property (PSel && !PWrite |-> PStrb == 4'd0)
        else uvm_report_error("SVA_APB", "PStrb high on a read");
    a_read_strb_low_cover: cover property (PSel && !PWrite |-> PStrb == 4'd0);

    a_known: assert property (PSel |-> !$isunknown({PEnable, PWrite, PAddr, PStrb}) && (!PWrite || !$isunknown(PWData)))
        else uvm_report_error("SVA_APB", "X on the APB control signals while selected");
    a_known_cover: cover property (PSel |-> !$isunknown({PEnable, PWrite, PAddr, PStrb}) && (!PWrite || !$isunknown(PWData)));

    // PSlvErr is sampled with the last access cycle: it must not be X there
    a_err_known: assert property (PSel && PEnable && PReady |-> !$isunknown(PSlvErr))
        else uvm_report_error("SVA_APB", "PSlvErr is X at the end of an access");
    a_err_known_cover: cover property (PSel && PEnable && PReady |-> !$isunknown(PSlvErr));

    // Transfer kinds the checks above must have seen
    c_write_access: cover property (PSel && PEnable && PReady && PWrite);
    c_read_access:  cover property (PSel && PEnable && PReady && !PWrite);
    c_back_to_back: cover property (PSel && PEnable && PReady ##1 PSel && !PEnable);

endmodule
