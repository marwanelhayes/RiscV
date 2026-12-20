import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;

// Used by execute_top and risc_top via bind.
interface flp_wr
(
    input clk,
    input logic rst,
    input logic valid,
    input logic hold,
    input logic [FINAL_FLP_WIDTH-1:0] InA,
    input logic [FINAL_FLP_WIDTH-1:0] InB,
    input logic [FINAL_FLP_WIDTH-1:0] InC,
    input logic [FINAL_DATA_WIDTH-1:0] IntA,
    input flp_t Fmt,
    input round_mode_t round_mode,
    input fpu_operation_t operation,

    input logic busy,
    input logic done,
    input fflags_t Fflags,
    input logic [FINAL_FLP_WIDTH-1:0] Result,
    input logic [FINAL_DATA_WIDTH-1:0] IntResult
);

    flp_interface flp_intf
    (
        .clk(clk)
    );

    // Copies the FPU DUT signals into the interface.
    always_comb
    begin
        flp_intf.rst = rst;
        flp_intf.valid_drv = valid;
        flp_intf.hold = hold;
        flp_intf.InA = InA;
        flp_intf.InB = InB;
        flp_intf.InC = InC;
        flp_intf.IntA = IntA;
        flp_intf.Fmt = Fmt;
        flp_intf.round_mode = round_mode;
        flp_intf.operation = operation;
        flp_intf.Accept = valid && !busy;

        flp_intf.busy = busy;
        flp_intf.done = done;
        flp_intf.Fflags = Fflags;
        flp_intf.Result = Result;
        flp_intf.IntResult = IntResult;
    end

    // Publishes the FPU virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual flp_interface)::set(null,"","FLP_INTF",flp_intf);
    end

endinterface
