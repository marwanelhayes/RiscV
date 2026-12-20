import uvm_pkg::*;

// Instantiated in bus_sva as ApbDev.
module APB_Assertions
#(
    parameter int OFF_W = 26
)
(
    input  logic             clk,
    input  logic             rst,
    input  logic             PSel,
    input  logic             PSelAny,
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
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that PENABLE is high only while some device is selected.
    a_enable_needs_sel: assert property (PEnable |-> PSelAny)
        else uvm_report_error("SVA_APB", "PEnable without PSel");
    // Covers PENABLE high with a device selected.
    a_enable_needs_sel_cover: cover property (PEnable |-> PSelAny);

    // Checks that a setup cycle is followed by an access cycle with the same select.
    a_setup_then_access: assert property (PSel && !PEnable |=> PSel && PEnable)
        else uvm_report_error("SVA_APB", "setup phase not followed by an access phase");
    // Covers a setup cycle followed by an access cycle.
    a_setup_then_access_cover: cover property (PSel && !PEnable |=> PSel && PEnable);

    // Checks that an access cycle is preceded by a setup cycle.
    a_enable_after_setup: assert property ($rose(PSel && PEnable) |-> $past(PSel && !PEnable))
        else uvm_report_error("SVA_APB", "PEnable rose without a preceding setup phase");
    // Covers an access cycle preceded by a setup cycle.
    a_enable_after_setup_cover: cover property ($rose(PSel && PEnable) |-> $past(PSel && !PEnable));

    // Checks that PENABLE is low on the cycle after each completed access.
    a_one_access: assert property (PSel && PEnable && PReady |=> !PEnable)
        else uvm_report_error("SVA_APB", "PEnable stayed high after the access completed");
    // Covers a completed access followed by an idle cycle.
    a_one_access_cover: cover property (PSel && PEnable && PReady |=> !PEnable);

    // Checks that address, direction, data and strobes are stable from setup to access.
    a_stable_setup: assert property (PSel && !PEnable |=> $stable({PAddr, PWrite, PWData, PStrb}))
        else uvm_report_error("SVA_APB", "address or control changed between setup and access");
    // Covers a setup phase followed by a stable access phase.
    a_stable_setup_cover: cover property (PSel && !PEnable |=> $stable({PAddr, PWrite, PWData, PStrb}));

    // Checks that address, direction, data and strobes stay stable while PREADY is low.
    a_stable_wait: assert property (PSel && PEnable && !PReady |=> PSel && PEnable && $stable({PAddr, PWrite, PWData, PStrb}))
        else uvm_report_error("SVA_APB", "access dropped or changed while PReady was low");
    // Covers an access wait cycle with stable signals.
    a_stable_wait_cover: cover property (PSel && PEnable && !PReady |=> PSel && PEnable && $stable({PAddr, PWrite, PWData, PStrb}));

    // Checks that PSTRB is zero on read transfers.
    a_read_strb_low: assert property (PSel && !PWrite |-> PStrb == 4'd0)
        else uvm_report_error("SVA_APB", "PStrb high on a read");
    // Covers a read transfer with PSTRB zero.
    a_read_strb_low_cover: cover property (PSel && !PWrite |-> PStrb == 4'd0);

    // Checks that control, address and strobe bits are known during a select, and write data on writes.
    a_known: assert property (PSel |-> !$isunknown({PEnable, PWrite, PAddr, PStrb}) && (!PWrite || !$isunknown(PWData)))
        else uvm_report_error("SVA_APB", "X on the APB control signals while selected");
    // Covers a select with known control, address and strobe bits.
    a_known_cover: cover property (PSel |-> !$isunknown({PEnable, PWrite, PAddr, PStrb}) && (!PWrite || !$isunknown(PWData)));

    // Checks that PSLVERR has no unknown bits when an access completes.
    a_err_known: assert property (PSel && PEnable && PReady |-> !$isunknown(PSlvErr))
        else uvm_report_error("SVA_APB", "PSlvErr is X at the end of an access");
    // Covers a completed access with a known PSLVERR.
    a_err_known_cover: cover property (PSel && PEnable && PReady |-> !$isunknown(PSlvErr));

    // Covers each transfer kind that the checks above depend on.
    c_write_access: cover property (PSel && PEnable && PReady && PWrite);
    // Covers a completed read access.
    c_read_access:  cover property (PSel && PEnable && PReady && !PWrite);
    // Covers a completed access followed directly by a setup phase.
    c_back_to_back: cover property (PSel && PEnable && PReady ##1 PSel && !PEnable);

endmodule
