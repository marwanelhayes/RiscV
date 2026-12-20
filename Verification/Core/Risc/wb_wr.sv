import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import pipe_pkg::*;

// Used by risc_top via bind.
interface wb_wr 
(
    input clk,
    input rst,
    input PCSrcE,
    input StallF,
    input [FINAL_DATA_WIDTH-1:0] PCPlus4F,
    input [FINAL_DATA_WIDTH-1:0] PCBranchE,
    input memwb_t MemWbW,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutPC,
    input logic TrapIsSet,

    input logic [FINAL_DATA_WIDTH-1:0] ResultW,
    input logic [FINAL_DATA_WIDTH-1:0] PCF
);


    writeback_interface wb_intf 
    (
        .clk(clk)
    );
    // Copies the write-back DUT signals into the interface.
    always @*
    begin
        wb_intf.rst = rst;
        wb_intf.PCSrcE = PCSrcE;
        wb_intf.StallF = StallF;
        wb_intf.PCPlus4F = PCPlus4F;
        wb_intf.PCBranchE = PCBranchE;
        wb_intf.ALUOutW = MemWbW.ALUOutW;
        wb_intf.ReadDataW = MemWbW.ReadDataW;
        wb_intf.SelectorW = MemWbW.SelectorW;
        wb_intf.CsrOutPC = CsrOutPC;
        wb_intf.TrapIsSet = TrapIsSet;
        wb_intf.CsrOutW = MemWbW.CsrOutW;
        wb_intf.PCPlus4W = MemWbW.PCPlus4W;
    
        wb_intf.ResultW = ResultW;
        wb_intf.PCF = PCF;

    end
    
    // Publishes the write-back virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual writeback_interface)::set(null,"","INTF",wb_intf.RISC);
    end
endinterface