import shared_pkg::*;

// Instantiated in risc_top.
interface risc_interface  
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);
    
    logic rst;
    logic ExternalInterrupt;
    logic TimerInterrupt;
    logic SoftwareInterrupt; 
    logic SExternalInterrupt;

    clocking cb @(posedge clk);
        default input #0; 
        default output #CLK;
        output rst;
        output ExternalInterrupt;
        output TimerInterrupt;
        output SoftwareInterrupt;
        output SExternalInterrupt;
    endclocking:cb


    // Clears the reset and interrupt inputs.
    task initialize;
        rst = 0;
        ExternalInterrupt = 0;
        TimerInterrupt = 0;
        SoftwareInterrupt = 0;
        SExternalInterrupt = 0;
        repeat(5)
        begin
            @(cb);
        end
        rst = 1;
    endtask:initialize

    modport DUT 
    (
        input clk, rst , ExternalInterrupt , TimerInterrupt , SoftwareInterrupt , SExternalInterrupt
    );

    modport TEST (clocking cb); 
endinterface: risc_interface