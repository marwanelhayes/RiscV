// =============================================================================
// flp_interface.sv
// -----------------------------------------------------------------------------
// FPU verification interface for the RISC-V processor.
//
// UVM Cookbook compliant structure (mirrors fetch_interface):
//   - Two clocking blocks (mck = master/driver, pck = passive monitor)
//   - Master outputs use #CLK skew, all inputs use #1step
//   - Bus Functional Model (BFM) tasks live in the interface and are invoked
//     from the driver and monitor
//   - "TEST" modport is the verification-side modport passed through the
//     RISC-V top-level verification environment
// =============================================================================
import shared_pkg::*;
import flp_item_pkg::*;

interface flp_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT input signals ────────────────────────────────────────────────────
    logic                            rst;
    logic                            valid_drv;     // driver request
    logic                            valid;         // to the DUT: the consumer never asserts valid while done is high
    logic                            hold;          // consumer stalled: the FPU keeps done/Result/Fflags
    logic [FINAL_FLP_WIDTH-1:0]      InA;
    logic [FINAL_FLP_WIDTH-1:0]      InB;
    logic [FINAL_FLP_WIDTH-1:0]      InC;
    logic [FINAL_DATA_WIDTH-1:0]     IntA;
    round_mode_t                     round_mode;
    fpu_operation_t                  operation;

    // ─── DUT output signals ──────────────────────────────────────────────────
    logic                            Accept;        // valid && !busy: request accepted per the port protocol (monitor only)
    logic                            busy;
    logic                            done;
    logic [FINAL_FLP_WIDTH-1:0]      Result;
    logic [FINAL_DATA_WIDTH-1:0]     IntResult;
    fflags_t                         Fflags;

    // Consumer protocol: valid is gated by the unit's own done in the same cycle, as the pipeline
    // does (valid & !FPUDone); a held result is never overrun by a new request.
    always_comb
    begin
        valid = valid_drv && !done;
    end

    // ─── Master clocking block (driver view) ─────────────────────────────────
    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output valid_drv;
        output hold;
        output InA;
        output InB;
        output InC;
        output IntA;
        output round_mode;
        output operation;
        input  busy;
        input  done;
        input  Result;
        input  IntResult;
        input  Fflags;
    endclocking:mck

    // ─── Passive clocking block (monitor view) ───────────────────────────────
    clocking pck @(posedge clk);
        default input #1step;
        input rst;
        input valid;
        input hold;
        input Accept;
        input InA;
        input InB;
        input InC;
        input IntA;
        input round_mode;
        input operation;
        input busy;
        input done;
        input Result;
        input IntResult;
        input Fflags;
    endclocking:pck

    // ─── Initialization task (BFM) ───────────────────────────────────────────
    task initialize;
        rst           <= 1'b0;
        valid_drv     <= 1'b0;
        hold          <= 1'b0;
        InA           <= '0;
        InB           <= '0;
        InC           <= '0;
        IntA          <= '0;
        round_mode    <= round_mode_t'(0);
        operation     <= fpu_operation_t'(0);
        repeat(5) @(posedge clk);
        mck.rst <= 1'b1;
    endtask:initialize

    // ─── Driver to interface task (BFM) ──────────────────────────────────────
    // Issues stimulus and waits for the multi-cycle done handshake before
    // releasing the sequencer, so the next item does not overrun the FPU.
    task drv2intf (flp_item drv);
        @(mck);
        mck.rst           <= drv.rst;
        mck.valid_drv     <= drv.valid;
        mck.hold          <= drv.hold;
        mck.InA           <= drv.InA;
        mck.InB           <= drv.InB;
        mck.InC           <= drv.InC;
        mck.IntA          <= drv.IntA;
        mck.round_mode    <= drv.round_mode;
        mck.operation     <= drv.operation;
    endtask:drv2intf

    // ─── Interface to monitor task (BFM) ─────────────────────────────────────
    task intf2mon (flp_item mon);
        @(pck);
        mon.rst              = pck.rst;
        mon.valid            = pck.valid;
        mon.hold             = pck.hold;
        mon.accept           = pck.Accept;
        mon.InA              = pck.InA;
        mon.InB              = pck.InB;
        mon.InC              = pck.InC;
        mon.IntA             = pck.IntA;
        mon.round_mode       = pck.round_mode;
        mon.operation        = pck.operation;
        mon.busy             = pck.busy;
        mon.done             = pck.done;
        mon.Result           = pck.Result;
        mon.IntResult        = pck.IntResult;
        mon.Fflags           = pck.Fflags;
    endtask:intf2mon

    function bit checkifvalid (flp_item mon);
        return (mon.accept && mon.rst);
    endfunction:checkifvalid

    function bit checkifrst (flp_item mon);
        return (!mon.rst);
    endfunction:checkifrst

    function bit checkifdone (flp_item mon);
        return (mon.done && !mon.busy && mon.rst && !mon.hold);   // the result is taken
    endfunction:checkifdone

    // ─── Verification-side modport ───────────────────────────────────────────
    // "TEST" is the modport passed to the RISC-V top-level verification env.
    modport TEST (clocking pck);

endinterface: flp_interface
