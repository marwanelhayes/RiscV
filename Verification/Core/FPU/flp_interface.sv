import shared_pkg::*;
import flp_item_pkg::*;

// Instantiated in flp_top as intf.
interface flp_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    logic                            rst;
    logic                            valid_drv;
    logic                            valid;
    logic                            hold;
    logic [FLEN-1:0]                   InA;
    logic [FLEN-1:0]                   InB;
    logic [FLEN-1:0]                   InC;
    logic [FINAL_DATA_WIDTH-1:0]     IntA;
    flp_t                            Fmt = SINGLE;
    round_mode_t                     round_mode;
    fpu_operation_t                  operation;

    logic                            Accept;
    logic                            busy;
    logic                            done;
    logic [FLEN-1:0]                   Result;
    logic [FINAL_DATA_WIDTH-1:0]     IntResult;
    fflags_t                         Fflags;

    // Consumer protocol: valid is gated by the unit's own done in the same cycle, as the pipeline
    always_comb
    begin
        valid = valid_drv && !done;
    end

    clocking mck @(posedge clk);
        default input #1step output #CLK;
        output rst;
        output valid_drv;
        output hold;
        output InA;
        output InB;
        output InC;
        output IntA;
        output Fmt;
        output round_mode;
        output operation;
        input  busy;
        input  done;
        input  Result;
        input  IntResult;
        input  Fflags;
    endclocking:mck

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
        input Fmt;
        input round_mode;
        input operation;
        input busy;
        input done;
        input Result;
        input IntResult;
        input Fflags;
    endclocking:pck

    // Drives idle values onto the interface signals at reset.
    task initialize;
        rst           <= 1'b0;
        valid_drv     <= 1'b0;
        hold          <= 1'b0;
        InA           <= '0;
        InB           <= '0;
        InC           <= '0;
        IntA          <= '0;
        Fmt           <= SINGLE;
        round_mode    <= round_mode_t'(0);
        operation     <= fpu_operation_t'(0);
        repeat(5) @(posedge clk);
        mck.rst <= 1'b1;
    endtask:initialize

    // Drives the driver item onto the interface through the master clocking block.
    task drv2intf (flp_item drv);
        @(mck);
        mck.rst           <= drv.rst;
        mck.valid_drv     <= drv.valid;
        mck.hold          <= drv.hold;
        mck.InA           <= drv.InA;
        mck.InB           <= drv.InB;
        mck.InC           <= drv.InC;
        mck.IntA          <= drv.IntA;
        mck.Fmt           <= drv.Fmt;
        mck.round_mode    <= drv.round_mode;
        mck.operation     <= drv.operation;
    endtask:drv2intf

    // Copies the interface signals into the monitor item through the passive clocking block.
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
        mon.Fmt              = pck.Fmt;
        mon.round_mode       = pck.round_mode;
        mon.operation        = pck.operation;
        mon.busy             = pck.busy;
        mon.done             = pck.done;
        mon.Result           = pck.Result;
        mon.IntResult        = pck.IntResult;
        mon.Fflags           = pck.Fflags;
    endtask:intf2mon

    // Returns true when an accepted operation is valid and out of reset.
    function bit checkifvalid (flp_item mon);
        return (mon.accept && mon.rst);
    endfunction:checkifvalid

    // Returns true while the interface is in reset.
    function bit checkifrst (flp_item mon);
        return (!mon.rst);
    endfunction:checkifrst

    // Returns true when an operation has completed without busy or hold.
    function bit checkifdone (flp_item mon);
        return (mon.done && !mon.busy && mon.rst && !mon.hold);
    endfunction:checkifdone

    modport TEST (clocking pck);

endinterface: flp_interface
