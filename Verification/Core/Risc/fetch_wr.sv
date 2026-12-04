// =============================================================================
// fetch_wr.sv
// -----------------------------------------------------------------------------
// Bind wrapper for the Fetch stage inside the full core (risc_top).
//
// Bound into the Fetch stage instance; copies its ports onto a fetch_interface
// and publishes it in uvm_config_db, so the Fetch stage environment
// monitors the stage passively inside riscv_processor.
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
interface fetch_wr 
(
    input                                    clk,
    input                                    rst,
    input priv_mode_t                        PrivMode,
    input logic       [7:0]                  PmpCfg          [PMP_ENTRIES],
    input logic       [PMP_ADDR_W-1:0]       PmpAddr         [PMP_ENTRIES],
    input             [FINAL_DATA_WIDTH-1:0] PCF,
    input                                    StallD,
    input                                    FlushD,
    input vm_mode_t                          SatpMode,
    input logic       [MMU_ASID_W-1:0]       SatpAsid,
    input logic                              MStatusSUM,
    input logic                              MStatusMXR,
    input logic                              TLBFlush,
    input logic                              TLBFlushAnyVA,
    input logic                              TLBFlushAnyAsid,
    input logic       [MMU_VPN_W-1:0]        TLBFlushVPN,
    input logic       [MMU_ASID_W-1:0]       TLBFlushAsid,
    input logic                              RefillI,
    input logic       [MMU_VPN_W-1:0]        RefillVPN,
    input logic       [MMU_PPN_W-1:0]        RefillPPN,
    input logic       [2:0]                  RefillLevel,
    input logic       [6:0]                  RefillFlags,
    input logic       [MMU_ASID_W-1:0]       RefillAsid,
    input logic                              FaultI,
    input logic                              FaultAccI,
    input logic                              ITLBMissF,
    input logic                              ITLBHit,
    input logic                              ITLBVAFault,
    input logic                              FaultClearI,
    
    input logic       [FINAL_DATA_WIDTH-1:0] PCPlus4D,
    input logic       [INSTR_WIDTH-1:0]      InstructionD,
    input logic                              ValidD,
    input logic                              FetchExcD,
    input exc_cause_t                        FetchExcCauseD,
    input logic       [FINAL_DATA_WIDTH-1:0] PCPlus4F
);

    fetch_interface fetch_intf 
    (
        .clk(clk)
    );
    always_comb 
    begin
        fetch_intf.rst = rst;
        fetch_intf.PrivMode = PrivMode;
        fetch_intf.PmpCfg = PmpCfg;
        fetch_intf.PmpAddr = PmpAddr;
        fetch_intf.PCF = PCF;
        fetch_intf.StallD = StallD;
        fetch_intf.FlushD = FlushD;
        fetch_intf.StallBit = StallD;     // in the core the request is the pin
        fetch_intf.FlushBit = FlushD;
        fetch_intf.SatpMode = SatpMode;
        fetch_intf.SatpAsid = SatpAsid;
        fetch_intf.MStatusSUM = MStatusSUM;
        fetch_intf.MStatusMXR = MStatusMXR;
        fetch_intf.TLBFlush = TLBFlush;
        fetch_intf.TLBFlushAnyVA = TLBFlushAnyVA;
        fetch_intf.TLBFlushAnyAsid = TLBFlushAnyAsid;
        fetch_intf.TLBFlushVPN = TLBFlushVPN;
        fetch_intf.TLBFlushAsid = TLBFlushAsid;
        fetch_intf.RefillI = RefillI;
        fetch_intf.RefillVPN = RefillVPN;
        fetch_intf.RefillPPN = RefillPPN;
        fetch_intf.RefillLevel = RefillLevel;
        fetch_intf.RefillAsid = RefillAsid;
        fetch_intf.RefillFlags = RefillFlags;
        fetch_intf.FaultI = FaultI;
        fetch_intf.FaultAccI = FaultAccI;
        fetch_intf.ITLBMissF = ITLBMissF;
        fetch_intf.ITLBHit = ITLBHit;
        fetch_intf.ITLBVAFault = ITLBVAFault;
        fetch_intf.HitLevel = '0;       // ITLB entry view is only tied in fetch_top
        fetch_intf.HitClass = '0;
        fetch_intf.FaultClearI = FaultClearI;
        fetch_intf.PCPlus4D = PCPlus4D ;
        fetch_intf.InstructionD = InstructionD ;
        fetch_intf.ValidD = ValidD ;
        fetch_intf.FetchExcD = FetchExcD;
        fetch_intf.FetchExcCauseD = FetchExcCauseD;
        fetch_intf.PCPlus4F = PCPlus4F ;
    end

    initial
    begin
        uvm_config_db #(virtual fetch_interface)::set(null,"","INTF",fetch_intf);
    end

endinterface

    