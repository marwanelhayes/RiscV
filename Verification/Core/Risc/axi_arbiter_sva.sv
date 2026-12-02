// =============================================================================
// axi_arbiter_sva.sv
// -----------------------------------------------------------------------------
// Timing assertions for axi_arbiter (card B7 W1): the core's one AXI4 master
// carries one transaction at a time, owned by I (read) or D (read or write).
// Checked against the card's contract, not against the RTL's internals beyond
// its owner register:
//   - nothing is forwarded while no master owns the bus (registered grant)
//   - the owner holds the bus until its transaction ends (RLAST beat / B)
//   - only the owner sees READY / R / B; I never writes
//   - D wins over a waiting I
//
// bind axi_arbiter axi_arbiter_sva ArbiterSva (.*);
// =============================================================================
import uvm_pkg::*;
import shared_pkg::*;

module axi_arbiter_sva
(
    input  logic        clk,
    input  logic        rst,
    input  logic [1:0]  State,          // 0 idle, 1 D read, 2 D write, 3 I read
    input  logic        ReadDone,
    input  logic        WriteDone,
    input  logic        IMARValid,
    input  logic        IMARReady,
    input  logic        IMRRValid,
    input  logic        DMARValid,
    input  logic        DMARReady,
    input  logic        DMRRValid,
    input  logic        DMAWValid,
    input  logic        DMAWReady,
    input  logic        DMWReady,
    input  logic        DMBValid,
    input  logic        MARValid,
    input  logic        MAWValid,
    input  logic        MWValid
);

    localparam logic [1:0] IDLE    = 2'd0;
    localparam logic [1:0] READ_D  = 2'd1;
    localparam logic [1:0] WRITE_D = 2'd2;
    localparam logic [1:0] READ_I  = 2'd3;

    default clocking @(posedge clk); endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // ─── No forwarding without an owner ───────────────────────────────────────
    a_idle_quiet: assert property (State == IDLE |-> !MARValid && !MAWValid && !MWValid)
        else uvm_report_error("SVA_ARBITER", "a VALID reached the bus while no master owned it");
    a_idle_quiet_cover: cover property (State == IDLE && (IMARValid || DMARValid || DMAWValid));

    // ─── The owner keeps the bus until its transaction ends ───────────────────
    a_owner_held: assert property (State != IDLE && !ReadDone && !WriteDone |=> State == $past(State))
        else uvm_report_error("SVA_ARBITER", "the bus changed owner in the middle of a transaction");
    a_owner_held_cover: cover property (State != IDLE && !ReadDone && !WriteDone ##1 State != IDLE);

    a_back_to_idle: assert property (ReadDone || WriteDone |=> State == IDLE)
        else uvm_report_error("SVA_ARBITER", "the owner did not release the bus after its last beat");
    a_back_to_idle_cover: cover property (ReadDone ##1 State == IDLE);

    // ─── Only the owner is answered ───────────────────────────────────────────
    a_i_answered: assert property (IMARReady || IMRRValid |-> State == READ_I)
        else uvm_report_error("SVA_ARBITER", "the I-cache saw READY or R data while not owning the bus");
    a_i_answered_cover: cover property (State == READ_I && IMRRValid);

    a_d_read_answered: assert property (DMARReady || DMRRValid |-> State == READ_D)
        else uvm_report_error("SVA_ARBITER", "the D side saw AR READY or R data while not owning a read");
    a_d_read_answered_cover: cover property (State == READ_D && DMRRValid);

    a_d_write_answered: assert property (DMAWReady || DMWReady || DMBValid |-> State == WRITE_D)
        else uvm_report_error("SVA_ARBITER", "the D side saw a write handshake while not owning a write");
    a_d_write_answered_cover: cover property (State == WRITE_D && DMBValid);

    // ─── D before I ───────────────────────────────────────────────────────────
    a_d_first: assert property (State == IDLE && DMARValid && IMARValid |=> State == READ_D)
        else uvm_report_error("SVA_ARBITER", "a waiting I read won over a D read");
    a_d_first_cover: cover property (State == IDLE && DMARValid && IMARValid);

    c_i_waits_for_d: cover property (State == READ_D && IMARValid);
    c_writeback_then_refill: cover property (WriteDone ##[1:3] State == READ_D);

endmodule
