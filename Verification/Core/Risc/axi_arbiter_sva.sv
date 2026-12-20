import uvm_pkg::*;
import shared_pkg::*;

// Used by risc_top and soc_top via bind.
module axi_arbiter_sva
(
    input  logic        clk,
    input  logic        rst,
    input  logic [1:0]  State,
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

    // While idle, no master VALID reaches the bus.
    a_idle_quiet: assert property (State == IDLE |-> !MARValid && !MAWValid && !MWValid)
        else uvm_report_error("SVA_ARBITER", "a VALID reached the bus while no master owned it");
    // Cover: a master requests while the bus is idle.
    a_idle_quiet_cover: cover property (State == IDLE && (IMARValid || DMARValid || DMAWValid));

    // The bus owner keeps the bus until its transaction ends.
    a_owner_held: assert property (State != IDLE && !ReadDone && !WriteDone |=> State == $past(State))
        else uvm_report_error("SVA_ARBITER", "the bus changed owner in the middle of a transaction");
    // Cover: the bus owner holds the bus across a cycle without finishing.
    a_owner_held_cover: cover property (State != IDLE && !ReadDone && !WriteDone ##1 State != IDLE);

    // The owner releases the bus after its last beat.
    a_back_to_idle: assert property (ReadDone || WriteDone |=> State == IDLE)
        else uvm_report_error("SVA_ARBITER", "the owner did not release the bus after its last beat");
    // Cover: the bus returns to idle after the last beat.
    a_back_to_idle_cover: cover property (ReadDone ##1 State == IDLE);

    // Only the I-side owner sees READY or R data.
    a_i_answered: assert property (IMARReady || IMRRValid |-> State == READ_I)
        else uvm_report_error("SVA_ARBITER", "the I-cache saw READY or R data while not owning the bus");
    // Cover: the I side receives R data while it owns the read.
    a_i_answered_cover: cover property (State == READ_I && IMRRValid);

    // Only the D-side read owner sees AR READY or R data.
    a_d_read_answered: assert property (DMARReady || DMRRValid |-> State == READ_D)
        else uvm_report_error("SVA_ARBITER", "the D side saw AR READY or R data while not owning a read");
    // Cover: the D side receives R data while it owns the read.
    a_d_read_answered_cover: cover property (State == READ_D && DMRRValid);

    // Only the D-side write owner sees write handshakes.
    a_d_write_answered: assert property (DMAWReady || DMWReady || DMBValid |-> State == WRITE_D)
        else uvm_report_error("SVA_ARBITER", "the D side saw a write handshake while not owning a write");
    // Cover: the D side receives a write response while it owns the write.
    a_d_write_answered_cover: cover property (State == WRITE_D && DMBValid);

    // A waiting D read wins over a waiting I read from idle.
    a_d_first: assert property (State == IDLE && DMARValid && IMARValid |=> State == READ_D)
        else uvm_report_error("SVA_ARBITER", "a waiting I read won over a D read");
    // Cover: a D read and an I read wait together in idle.
    a_d_first_cover: cover property (State == IDLE && DMARValid && IMARValid);

    // Cover: an I read waits while the D side owns the bus.
    c_i_waits_for_d: cover property (State == READ_D && IMARValid);
    // Cover: a write-back is followed by a refill read.
    c_writeback_then_refill: cover property (WriteDone ##[1:3] State == READ_D);

endmodule
