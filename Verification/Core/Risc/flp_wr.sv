// =============================================================================
// flp_wr.sv
// -----------------------------------------------------------------------------
// Bind wrapper for the FPU inside the full core (risc_top).
//
// Bound into the FPU instance; copies its ports onto a flp_interface
// and publishes it in uvm_config_db, so the FPU environment
// monitors the stage passively inside riscv_processor.
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;

interface flp_wr
(
    input clk,
    input logic rst,
    input logic valid,
    input logic hold,
    input logic [ (FINAL_PRECISION == SINGLE) ? 31 : 63 :0] InA,
    input logic [ (FINAL_PRECISION == SINGLE) ? 31 : 63 :0] InB,
    input logic [ (FINAL_PRECISION == SINGLE) ? 31 : 63 :0] InC,
    input logic [FINAL_DATA_WIDTH-1:0] IntA,
    input round_mode_t round_mode,
    input fpu_operation_t operation,

    input logic busy,
    input logic done,
    input fflags_t Fflags,
    input logic [ (FINAL_PRECISION == SINGLE) ? 31 : 63 :0] Result,
    input logic [FINAL_DATA_WIDTH-1:0] IntResult
);

    flp_interface flp_intf
    (
        .clk(clk)
    );

    always_comb
    begin
        flp_intf.rst = rst;
        flp_intf.valid_drv = valid;       // the interface gates it with !done, as the pipeline already does
        flp_intf.hold = hold;
        flp_intf.InA = InA;
        flp_intf.InB = InB;
        flp_intf.InC = InC;
        flp_intf.IntA = IntA;
        flp_intf.round_mode = round_mode;
        flp_intf.operation = operation;
        flp_intf.Accept = valid && !busy;   // request accepted per the port protocol

        flp_intf.busy = busy;
        flp_intf.done = done;
        flp_intf.Fflags = Fflags;
        flp_intf.Result = Result;
        flp_intf.IntResult = IntResult;
    end

    initial
    begin
        uvm_config_db #(virtual flp_interface)::set(null,"","FLP_INTF",flp_intf);
    end

endinterface
