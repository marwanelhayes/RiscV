// =============================================================================
// csr_wr.sv
// -----------------------------------------------------------------------------
// Bind wrapper for the CSR file inside the full core (risc_top).
//
// Bound into the CSR file instance; copies its ports onto a csr_interface
// and publishes it in uvm_config_db, so the CSR file environment
// monitors the stage passively inside riscv_processor.
// =============================================================================
import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;

interface csr_wr
(
    input                                     clk,
    input logic                               rst,
    input csr_t                               CsrOperation,
    input gpr_t                               Rs,
    input logic                               ExcValid,
    input exc_cause_t                         ExcCause,
    input logic                               mret,
    input logic                               sret,
    input logic        [FINAL_DATA_WIDTH-1:0] PC,
    input logic        [FINAL_DATA_WIDTH-1:0] Address,
    input logic                               CsrAccess,
    input logic        [FINAL_DATA_WIDTH-1:0] CsrIn,
    input logic                               Commit,
    input logic                               Wfi,
    input logic                               SfenceVma,
    input logic        [MMU_ASID_W-1:0]       SfenceAsid,
    input logic                               FpOp,
    input logic                               FpRegWrite,
    input logic        [63:0]                 MTime,
    input logic                               TimerInterrupt,
    input logic                               ExternalInterrupt,
    input logic                               SoftwareInterrupt,
    input logic                               SExternalInterrupt,
    input csr_index_t                         CsrIndex,
    input logic        [FINAL_DATA_WIDTH-1:0] CsrOutPC,
    input logic        [FINAL_DATA_WIDTH-1:0] CsrOut,
    input logic                               TrapIsSet,
    input logic                               TrapTaken,
    input logic                               InterruptPending,
    input round_mode_t                        RoundingMode,
    input priv_mode_t                         PrivMode,
    input priv_mode_t                         DataMode,
    input vm_mode_t                           SatpMode,
    input logic        [MMU_ASID_W-1:0]       SatpAsid,
    input logic        [MMU_PPN_W-1:0]        SatpPpn,
    input logic                               MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid,
    input logic                               WfiStall
);

    csr_interface csr_intf
    (
        .clk(clk)
    );

    always_comb
    begin
        csr_intf.rst = rst;
        csr_intf.CsrOperation = CsrOperation;
        csr_intf.Rs = Rs;
        csr_intf.ExcValid = ExcValid;
        csr_intf.ExcCause = ExcCause;
        csr_intf.mret = mret;
        csr_intf.sret = sret;
        csr_intf.PC = PC;
        csr_intf.Address = Address;
        csr_intf.CsrAccess = CsrAccess;
        csr_intf.CsrIn = CsrIn;
        csr_intf.Commit = Commit;
        csr_intf.Wfi = Wfi;
        csr_intf.SfenceVma = SfenceVma;
        csr_intf.SfenceAsid = SfenceAsid;
        csr_intf.FpOp = FpOp;
        csr_intf.FpRegWrite = FpRegWrite;
        csr_intf.MTime = MTime;
        csr_intf.TimerInterrupt = TimerInterrupt;
        csr_intf.ExternalInterrupt = ExternalInterrupt;
        csr_intf.SoftwareInterrupt = SoftwareInterrupt;
        csr_intf.SExternalInterrupt = SExternalInterrupt;
        csr_intf.CsrIndex = CsrIndex;
        csr_intf.CsrOutPC = CsrOutPC;
        csr_intf.CsrOut = CsrOut;
        csr_intf.TrapIsSet = TrapIsSet;
        csr_intf.TrapTaken = TrapTaken;
        csr_intf.InterruptPending = InterruptPending;
        csr_intf.RoundingMode = RoundingMode;
        csr_intf.PrivMode = PrivMode;
        csr_intf.DataMode = DataMode;
        csr_intf.WfiStall = WfiStall;
        csr_intf.SatpMode = SatpMode;
        csr_intf.SatpAsid = SatpAsid;
        csr_intf.SatpPpn = SatpPpn;
        csr_intf.MStatusSUM = MStatusSUM;
        csr_intf.MStatusMXR = MStatusMXR;
        csr_intf.TLBFlush = TLBFlush;
        csr_intf.TLBFlushAnyVA = TLBFlushAnyVA;
        csr_intf.TLBFlushAnyAsid = TLBFlushAnyAsid;
    end

    initial
    begin
        uvm_config_db #(virtual csr_interface)::set(null,"","CSR_INTF",csr_intf);
    end
endinterface
