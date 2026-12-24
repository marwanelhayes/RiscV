import uvm_pkg::*;
import shared_pkg::*;

// Used by risc_fpu via bind as FpuSva.
module fpu_sva #(parameter int WIDTH = 32) (
    input logic clk, rst,
    input logic valid, hold, busy, done, req_accept, req_complete,
    input logic [WIDTH-1:0] Result,
    input logic [FINAL_DATA_WIDTH-1:0] IntResult,
    input fflags_t Fflags,
    input fpu_operation_t operation
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    fpu_operation_t accepted_op;
    // Captures the operation code on each accepted request.
    always_ff @(posedge clk)
    begin
        if(req_accept)
        begin
            accepted_op <= operation;
        end
    end
    logic NoFlagOp;
    // Derives NoFlagOp for operations that never raise floating-point flags.
    always_comb
    begin
        NoFlagOp = accepted_op inside {FSGNJ_S, FSGNJN_S, FSGNJX_S, FMV_X_S, FMV_S_X, FCLASS_S};
    end

    logic AfterReset;
    // Tracks the window from a reset to the next accepted request.
    always_ff @(posedge clk)
    begin
        if(!rst)
        begin
            AfterReset <= 1'b1;
        end
        else if(req_accept)
        begin
            AfterReset <= 1'b0;
        end
    end

    // Checks that reset clears busy, done, results and flags and that nothing appears before a new request.
    a_reset_clear: assert property (disable iff (1'b0) AfterReset |->
                                    !busy && !done && Result == '0 && IntResult == '0 && Fflags == '0)
        else uvm_report_error("SVA_FPU", "state or a late result visible after reset");
    // Covers a cleared unit after a reset.
    a_reset_clear_cover: cover property (disable iff (1'b0) AfterReset && !busy && !done);
    // Covers a reset of an idle unit.
    c_reset_idle: cover property (disable iff (1'b0) rst && !valid && !busy && !done ##1 !rst);
    // Covers a reset shortly after a result was taken.
    c_reset_after_done: cover property (disable iff (1'b0) rst && done && !hold ##1 rst && !busy && !done ##1 !rst);
    // Covers a reset of a running operation.
    c_reset_busy: cover property (disable iff (1'b0) rst && busy ##1 !rst);
    // Covers a reset on the cycle that would accept a request.
    c_reset_accept: cover property (disable iff (1'b0) rst && !busy && !done ##1 !rst && valid);
    // Covers a reset of a stalled result.
    c_reset_held_done: cover property (disable iff (1'b0) rst && done && hold ##1 !rst && hold);
    // Covers a request waiting on a busy unit.
    c_held_request: cover property ((valid && busy) [*2]);

    // Check acceptance against the visible slot state on every cycle.
    a_slot: assert property (req_accept == (valid && !busy && !done))
        else uvm_report_error("SVA_FPU", "request acceptance disagrees with the free slot");
    // Exercise a new request while an older operation is busy.
    a_slot_cover: cover property (valid && busy && !req_accept);
    // Preserve integer results during writeback stalls.
    a_int_hold: assert property (done && hold |=> $stable(IntResult))
        else uvm_report_error("SVA_FPU", "integer result changed while stalled");
    // Exercise a stalled integer result.
    a_int_hold_cover: cover property (done && hold ##1 $stable(IntResult));
    // Checks that an accepted request makes the unit busy and not done.
    a_accept: assert property (req_accept |=> busy && !done)
        else uvm_report_error("SVA_FPU", "accepted request did not start (busy low or done high)");
    // Covers an accepted request making the unit busy.
    a_accept_cover: cover property (req_accept |=> busy && !done);
    // Checks that a busy operation without completion stays busy and not done.
    a_busy: assert property (busy && !req_complete |=> busy && !done)
        else uvm_report_error("SVA_FPU", "busy dropped / done rose before the unit completed");
    // Covers a busy operation without completion.
    a_busy_cover: cover property (busy && !req_complete |=> busy && !done);
    // Checks that a completing operation raises done and clears busy.
    a_complete: assert property (req_complete |=> done && !busy)
        else uvm_report_error("SVA_FPU", "completion did not raise done the next cycle");
    // Covers a completing operation raising done.
    a_complete_cover: cover property (req_complete |=> done && !busy);
    // Checks that busy and done are never asserted together.
    a_exclusive: assert property (!(busy && done))
        else uvm_report_error("SVA_FPU", "busy and done both high");
    // Covers the exclusive busy and done states.
    a_exclusive_cover: cover property (!(busy && done));
    // Checks that no request is valid while done is asserted.
    a_no_valid_while_done: assert property (done |-> !valid)
        else uvm_report_error("SVA_FPU", "valid asserted while done is high (consumer protocol: a held result must be taken first)");
    // Covers a done cycle with no valid request.
    a_no_valid_while_done_cover: cover property (done |-> !valid);
    // Checks that Result is held stable while a done result is stalled.
    a_hold: assert property (done && hold |=> done && $stable(Result))
        else uvm_report_error("SVA_FPU", "done/Result lost while the consumer is stalled");
    // Covers a stalled done result holding Result.
    a_hold_cover: cover property (done && hold |=> done && $stable(Result));
    // Checks that Fflags is held stable while a done result is stalled.
    a_fflags_hold: assert property (done && hold |=> $stable(Fflags))
        else uvm_report_error("SVA_FPU", "Fflags changed while the consumer is stalled");
    // Covers a stalled done result holding Fflags.
    a_fflags_hold_cover: cover property (done && hold |=> $stable(Fflags));
    // Checks that operations without flag behaviour leave Fflags at zero.
    a_fflags_zero: assert property (done && NoFlagOp |-> Fflags == '0)
        else uvm_report_error("SVA_FPU", "FSGNJ/FMV/FCLASS raised an exception flag");
    // Covers a no-flag operation completing with Fflags at zero.
    a_fflags_zero_cover: cover property (done && NoFlagOp |-> Fflags == '0);
    // Covers a completion of an operation that produces no flags.
    c_fflags_zero_op: cover property (done && NoFlagOp);
    // Checks that done drops after a completed result is released.
    a_release: assert property (done && !hold |=> !done)
        else uvm_report_error("SVA_FPU", "done held after the consumer took the result");
    // Covers a released done result dropping done.
    a_release_cover: cover property (done && !hold |=> !done);
    // Checks that Result stays stable while no operation completes and no held result is released.
    a_result_stable: assert property (!req_complete && !(done && !hold) |=> $stable(Result))
        else uvm_report_error("SVA_FPU", "Result changed outside a completion/release");
    // Covers Result staying stable between operations.
    a_result_stable_cover: cover property (!req_complete && !(done && !hold) |=> $stable(Result));
    // Keep the integer result unchanged outside a completion or a release.
    a_int_stable: assert property (!req_complete && !(done && !hold) |=> $stable(IntResult))
        else uvm_report_error("SVA_FPU", "IntResult changed outside a completion/release");
    // Exercise an unchanged integer result.
    a_int_stable_cover: cover property (!req_complete && !(done && !hold) |=> $stable(IntResult));
    // Checks that busy and done contain no X values.
    a_known: assert property (!$isunknown({busy, done}))
        else uvm_report_error("SVA_FPU", "X on busy/done");
    // Covers busy and done being known.
    a_known_cover: cover property (!$isunknown({busy, done}));
    // Covers handshake states that the item-level subscriber cannot see, since it observes only finished operations.
    c_busy_during_op: cover property (req_accept ##1 busy && !done);
    // Covers a busy cycle with done low.
    c_done_low_while_busy: cover property (busy && !done);
    // Covers an idle cycle with no valid, busy or done.
    c_valid_low_between_ops: cover property (!valid && !busy && !done);
endmodule
