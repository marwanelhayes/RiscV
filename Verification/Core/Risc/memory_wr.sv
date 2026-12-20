import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import pipe_pkg::*;

// Used by risc_top via bind.
interface memory_wr
(
    input clk,
    input rst,
    input priv_mode_t DataMode,
    input logic [7:0] PmpCfg [PMP_ENTRIES],
    input logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES],
    input exmem_t ExMemM,
    input TrapPendingM,
    input FlushW,
    input StallW,
    input logic CacheHitM,
    input logic CacheHitC,
    input logic DataExcM,
    input exc_cause_t DataExcCauseM,
    input logic [FINAL_DATA_WIDTH-1:0] DataTvalM,
    input mis_state_t MisState,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutM,
    input vm_mode_t SatpMode,
    input logic [MMU_ASID_W-1:0] SatpAsid,
    input logic [MMU_PPN_W-1:0] SatpPpn,
    input logic MStatusSUM,
    input logic MStatusMXR,
    input logic TLBFlush,
    input logic TLBFlushAnyVA,
    input logic TLBFlushAnyAsid,
    input logic [MMU_VPN_W-1:0] TLBFlushVPN,
    input logic [MMU_ASID_W-1:0] TLBFlushAsid,
    input logic ITLBMissF,
    input logic [FINAL_DATA_WIDTH-1:0] VAddrI,
    input logic FaultClearI,
    input logic PTWBusy,
    input logic ITLBWaitF,
    input logic RefillI,
    input logic [MMU_VPN_W-1:0] RefillVPN,
    input logic [MMU_PPN_W-1:0] RefillPPN,
    input logic [2:0] RefillLevel,
    input logic [6:0] RefillFlags,
    input logic [MMU_ASID_W-1:0] RefillAsid,
    input logic DTLBHit,
    input logic DTLBVAFault,
    input logic FaultI,
    input logic FaultAccI,

    input memwb_t MemWbW
);
    mem_interface mem_intf
    (
        .clk(clk)
    );
    // Copies the memory-stage DUT signals into the interface.
    always_comb
    begin
        mem_intf.rst = rst;
        mem_intf.DataMode = DataMode;
        mem_intf.PmpCfg = PmpCfg;
        mem_intf.PmpAddr = PmpAddr;
        mem_intf.ValidM = ExMemM.ValidM;
        mem_intf.TrapPendingM = TrapPendingM;
        mem_intf.FlushW = FlushW;
        mem_intf.MemReadM = ExMemM.MemReadM;
        mem_intf.StallW = StallW;
        mem_intf.CacheHitM = CacheHitM;
        mem_intf.CacheHitC = CacheHitC;
        mem_intf.DataExcM = DataExcM;
        mem_intf.DataExcCauseM = DataExcCauseM;
        mem_intf.DataTvalM = DataTvalM;
        mem_intf.MisPart = MisState;
        mem_intf.ALUOutM = ExMemM.ALUOutM;
        mem_intf.WriteDataM = ExMemM.WriteDataM;
        mem_intf.PCPlus4M = ExMemM.PCPlus4M;
        mem_intf.RdM = ExMemM.RdM;
        mem_intf.funct3M = ExMemM.funct3M;
        mem_intf.RegWriteM = ExMemM.RegWriteM;
        mem_intf.CsrOutM = CsrOutM;
        mem_intf.SelectorM = ExMemM.SelectorM;
        mem_intf.MemWriteM = ExMemM.MemWriteM;
        mem_intf.RdFM = ExMemM.RdFM;
        mem_intf.FPUOutM = ExMemM.FPUOutM;
        mem_intf.FpStoreDataM = ExMemM.FpStoreDataM;
        mem_intf.MoveOperationM = ExMemM.MoveOperationM;
        mem_intf.FPURegWriteM = ExMemM.FPURegWriteM;
        mem_intf.FpLoadM = ExMemM.FpLoadM;
        mem_intf.AmoM = ExMemM.AmoM;
        mem_intf.AmoOpM = ExMemM.AmoOpM;
        mem_intf.SatpMode = SatpMode;
        mem_intf.SatpAsid = SatpAsid;
        mem_intf.SatpPpn = SatpPpn;
        mem_intf.MStatusSUM = MStatusSUM;
        mem_intf.MStatusMXR = MStatusMXR;
        mem_intf.TLBFlush = TLBFlush;
        mem_intf.TLBFlushAnyVA = TLBFlushAnyVA;
        mem_intf.TLBFlushAnyAsid = TLBFlushAnyAsid;
        mem_intf.TLBFlushVPN = TLBFlushVPN;
        mem_intf.TLBFlushAsid = TLBFlushAsid;
        mem_intf.FenceIM = ExMemM.FenceIM;
        mem_intf.ITLBMissF = ITLBMissF;
        mem_intf.VAddrI = VAddrI;
        mem_intf.FaultClearI = FaultClearI;
        mem_intf.PTWBusy = PTWBusy;
        mem_intf.ITLBWaitF = ITLBWaitF;
        mem_intf.RefillI = RefillI;
        mem_intf.RefillVPN = RefillVPN;
        mem_intf.RefillPPN = RefillPPN;
        mem_intf.RefillLevel = RefillLevel;
        mem_intf.RefillAsid = RefillAsid;
        mem_intf.DTLBHit = DTLBHit;
        mem_intf.DTLBVAFault = DTLBVAFault;
        mem_intf.PtePmpFault = 1'b0;
        mem_intf.HitLevel = '0;
        mem_intf.HitClass = '0;
        mem_intf.RefillFlags = RefillFlags;
        mem_intf.FaultI = FaultI;
        mem_intf.FaultAccI = FaultAccI;

        mem_intf.ValidW = MemWbW.ValidW;
        mem_intf.ReadDataW = MemWbW.ReadDataW;
        mem_intf.RdW = MemWbW.RdW;
        mem_intf.RegWriteW = MemWbW.RegWriteW;
        mem_intf.SelectorW = MemWbW.SelectorW;
        mem_intf.PCPlus4W = MemWbW.PCPlus4W;
        mem_intf.CsrOutW = MemWbW.CsrOutW;
        mem_intf.ALUOutW = MemWbW.ALUOutW;
        mem_intf.RdFW = MemWbW.RdFW;
        mem_intf.FPUOutW = MemWbW.FPUOutW;
        mem_intf.MoveOperationW = MemWbW.MoveOperationW;
        mem_intf.FPURegWriteW = MemWbW.FPURegWriteW;
    end

    // Publishes the memory virtual interface in the configuration database.
    initial
    begin
        uvm_config_db #(virtual mem_interface)::set(null,"","INTF",mem_intf.RISC);
    end


endinterface
