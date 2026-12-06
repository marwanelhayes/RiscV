// =============================================================================
// hazard_wr.sv
// -----------------------------------------------------------------------------
// Bind wrapper for the Hazard unit inside the full core (risc_top).
//
// Bound into the Hazard unit instance; copies its ports onto a hazard_interface
// and publishes it in uvm_config_db, so the Hazard unit environment
// monitors the stage passively inside riscv_processor.
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;

interface hazard_wr 
(   
    input   gpr_t Rs1E,
    input   gpr_t Rs2E,
    input   gpr_t RdE,
    input   gpr_t Rs1D, 
    input   gpr_t Rs2D, 
    input   gpr_t RdM,
    input   gpr_t RdW,
    input   logic RegWriteM,
    input   logic RegWriteW,
    input   selector_t SelectorE,
    input   logic PCSrcE,
    input   logic TrapIsSet,
    input   logic TrapTakenM,
    input   logic SerializeM,
    input   fpr_t RdFM,
    input   fpr_t RdFW,
    input   fpr_t Rs1FE,
    input   fpr_t Rs2FE,
    input   fpr_t Rs3FE,
    input   fpr_t RdFE,
    input   fpr_t Rs1FD,
    input   fpr_t Rs2FD,
    input   fpr_t Rs3FD,
    input   logic FpLoadE,
    input   logic FpReadsD,
    input   logic FPURegWriteM,
    input   logic FPURegWriteW,
    input   logic FPUValidE,
    input   logic FPUDoneE,
    input   logic ICacheHit,
    input   logic DCacheHit,
    input   logic FenceIBusyM,
    input   logic FenceIFlush,
    input   logic WfiStallE,
    input   logic PTWBusy,
    input   logic ITLBWaitF,
    
    input  logic [2:0] ForwardAE,
    input  logic [2:0] ForwardBE,
    input  logic StallD,
    input  logic StallF,
    input  logic FlushE,
    input  logic FlushD,
    input  logic StallE,
    input  logic StallM,
    input  logic StallW,
    input  logic FlushM,
    input  logic FlushW,
    input  logic [1:0] ForwardFloatingAE,
    input  logic [1:0] ForwardFloatingBE,
    input  logic [1:0] ForwardFloatingCE
);

    bit clk;


    always_comb
    begin
        hazard_intf.Rs1E =Rs1E; 
        hazard_intf.Rs2E =Rs2E; 
        hazard_intf.RdE =RdE; 
        hazard_intf.Rs1D =Rs1D;  
        hazard_intf.Rs2D =Rs2D;  
        hazard_intf.RdM =RdM; 
        hazard_intf.RdW =RdW; 
        hazard_intf.RegWriteM =RegWriteM; 
        hazard_intf.RegWriteW =RegWriteW; 
        hazard_intf.SelectorE =SelectorE; 
        hazard_intf.PCSrcE =PCSrcE;  
        hazard_intf.TrapIsSet = TrapIsSet;
        hazard_intf.TrapTakenM = TrapTakenM;
        hazard_intf.SerializeM = SerializeM;
        hazard_intf.RdFM = RdFM;
        hazard_intf.RdFW = RdFW;
        hazard_intf.Rs1FE = Rs1FE;
        hazard_intf.Rs2FE = Rs2FE;
        hazard_intf.Rs3FE = Rs3FE;
        hazard_intf.RdFE = RdFE;
        hazard_intf.Rs1FD = Rs1FD;
        hazard_intf.Rs2FD = Rs2FD;
        hazard_intf.Rs3FD = Rs3FD;
        hazard_intf.FpLoadE = FpLoadE;
        hazard_intf.FpReadsD = FpReadsD;
        hazard_intf.FPURegWriteM = FPURegWriteM;
        hazard_intf.FPURegWriteW = FPURegWriteW;
        hazard_intf.FPUValidE = FPUValidE;
        hazard_intf.FPUDoneE = FPUDoneE;
        hazard_intf.ICacheHit = ICacheHit;
        hazard_intf.DCacheHit = DCacheHit;
        hazard_intf.FenceIBusyM = FenceIBusyM;
        hazard_intf.FenceIFlush = FenceIFlush;
        hazard_intf.WfiStallE = WfiStallE;
        hazard_intf.PTWBusy = PTWBusy;
        hazard_intf.ITLBWaitF = ITLBWaitF;
    
        hazard_intf.ForwardAE = ForwardAE;
        hazard_intf.ForwardBE = ForwardBE;
        hazard_intf.StallD = StallD;
        hazard_intf.StallF = StallF;
        hazard_intf.FlushE = FlushE;
        hazard_intf.FlushD = FlushD;  
        hazard_intf.StallE = StallE;
        hazard_intf.StallM = StallM;
        hazard_intf.StallW = StallW;
        hazard_intf.FlushM = FlushM;
        hazard_intf.FlushW = FlushW;
        hazard_intf.ForwardFloatingAE = ForwardFloatingAE;
        hazard_intf.ForwardFloatingBE = ForwardFloatingBE;
        hazard_intf.ForwardFloatingCE = ForwardFloatingCE;
    end

    initial 
    begin
        clk = 0;
        forever 
        begin
            #(CLK_PERIOD/2) clk = !clk;
        end
    end

    hazard_interface hazard_intf 
    (
        .clk(clk)
    );
    
    initial
    begin
        uvm_config_db #(virtual hazard_interface)::set(null,"","INTF",hazard_intf.RISC);
    end

endinterface
