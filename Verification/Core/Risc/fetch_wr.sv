import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import pipe_pkg::*;
// Used by risc_top via bind.
interface fetch_wr 
(
    input clk,
    input rst,
    input priv_mode_t PrivMode,
    input logic [7:0] PmpCfg [PMP_ENTRIES],
    input logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES],
    input [FINAL_DATA_WIDTH-1:0] PCF,
    input StallD,
    input FlushD,
    input vm_mode_t SatpMode,
    input logic [MMU_ASID_W-1:0] SatpAsid,
    input logic MStatusSUM,
    input logic MStatusMXR,
    input logic TLBFlush,
    input logic TLBFlushAnyVA,
    input logic TLBFlushAnyAsid,
    input logic [MMU_VPN_W-1:0] TLBFlushVPN,
    input logic [MMU_ASID_W-1:0] TLBFlushAsid,
    input logic RefillI,
    input logic [MMU_VPN_W-1:0] RefillVPN,
    input logic [MMU_PPN_W-1:0] RefillPPN,
    input logic [2:0] RefillLevel,
    input logic [6:0] RefillFlags,
    input logic [MMU_ASID_W-1:0] RefillAsid,
    input logic FaultI,
    input logic FaultAccI,
    input logic FenceIM,
    input logic ITLBMissF,
    input logic ITLBHit,
    input logic ITLBVAFault,
    input logic FaultClearI,
    
    input ifid_t IfIdD,
    input logic [FINAL_DATA_WIDTH-1:0] PCPlus4F,
    input logic [FINAL_DATA_WIDTH-1:0] FetchVAddrF,
    input logic CacheHitF,
    input logic CacheHitRawF,
    input logic [15:0] ParcelF
);

    fetch_interface fetch_intf 
    (
        .clk(clk)
    );
    // Copies the fetch-stage DUT signals into the interface.
    always_comb 
    begin
        fetch_intf.rst = rst;
        fetch_intf.PrivMode = PrivMode;
        fetch_intf.PmpCfg = PmpCfg;
        fetch_intf.PmpAddr = PmpAddr;
        fetch_intf.PCF = PCF;
        fetch_intf.StallD = StallD;
        fetch_intf.FlushD = FlushD;
        fetch_intf.StallBit = StallD;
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
        fetch_intf.FenceIM = FenceIM;
        fetch_intf.ITLBMissF = ITLBMissF;
        fetch_intf.ITLBHit = ITLBHit;
        fetch_intf.ITLBVAFault = ITLBVAFault;
        fetch_intf.HitLevel = '0;
        fetch_intf.HitClass = '0;
        fetch_intf.FaultClearI = FaultClearI;
        fetch_intf.PCPlus4D = IfIdD.PCPlus4D;
        fetch_intf.InstructionD = IfIdD.InstructionD;
        fetch_intf.ValidD = IfIdD.ValidD;
        fetch_intf.FetchExcD = IfIdD.FetchExcD;
        fetch_intf.FetchExcCauseD = IfIdD.FetchExcCauseD;
        fetch_intf.PCPlus4F = PCPlus4F ;
        fetch_intf.IsCompressedD = IfIdD.IsCompressedD;
        fetch_intf.FetchExcHiD = IfIdD.FetchExcHiD;
        fetch_intf.FetchVAddrF = FetchVAddrF;
        fetch_intf.CacheHitF = CacheHitF;
        fetch_intf.CacheHitRawF = CacheHitRawF;
        fetch_intf.ParcelF = ParcelF;
    end

    // Publishes the fetch virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual fetch_interface)::set(null,"","INTF",fetch_intf);
    end

endinterface

    