// =============================================================================
// clint_sva.sv
// -----------------------------------------------------------------------------
// Timing and register rules of the CLINT (ACLINT MTIMER + MSWI, card B7 W3a),
// decoded from the APB pins, not from the RTL's own select signals:
//   a_reset      reset values (mtime 0, mtimecmp all ones, msip 0)
//   a_irq        MTimerIrq == (mtime >= mtimecmp) every cycle (unsigned 64-bit)
//   a_soft       MSoftIrq == msip
//   a_port       PReady = 1, PSlvErr = 0
//   a_step       mtime steps by 0 or 1 unless written
//   a_div        mtime steps by exactly 1 over any TIMEBASE_DIV clocks without a write
//   a_strb_*     a byte-strobe write changes only the strobed bytes and takes their data
//   a_hold_*     msip and mtimecmp change only by a write to them
//   a_unmapped_* an unmapped offset reads 0 and a write to it changes nothing
//
// Bound by clint_top:  bind clint clint_sva #(.TIMEBASE_DIV(TIMEBASE_DIV)) ClintSva (.*);
// =============================================================================
import shared_pkg::*;
import uvm_pkg::*;

module clint_sva #(parameter int TIMEBASE_DIV = SOC_TIMEBASE_DIV)
(
    input logic         clk,
    input logic         rst,
    input logic         PSel, PEnable, PWrite,
    input logic [15:0]  PAddr,
    input logic [31:0]  PWData,
    input logic [3:0]   PStrb,
    input logic [31:0]  PRData,
    input logic         PReady, PSlvErr,
    input logic         MTimerIrq, MSoftIrq,
    input logic         MsipBit,
    input logic [63:0]  TimeCmp,
    input logic [63:0]  TimeCnt
);
    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    // ── Access decode from the pins ─────────────────────────────────────────────
    logic Access, MsipWr, CmpLoWr, CmpHiWr, TimeLoWr, TimeHiWr, TimeWr, Unmapped;
    always_comb
    begin
        Access   = PSel && PEnable;
        MsipWr   = Access && PWrite && PAddr == 16'h0000;
        CmpLoWr  = Access && PWrite && PAddr == 16'h4000;
        CmpHiWr  = Access && PWrite && PAddr == 16'h4004;
        TimeLoWr = Access && PWrite && PAddr == 16'hBFF8;
        TimeHiWr = Access && PWrite && PAddr == 16'hBFFC;
        TimeWr   = TimeLoWr || TimeHiWr;
        Unmapped = !(PAddr inside {16'h0000, 16'h4000, 16'h4004, 16'hBFF8, 16'hBFFC});
    end

    // ── Reset (asynchronous: checked while rst is low) ──────────────────────────
    a_reset: assert property (disable iff (rst === 1'bx) !rst |-> TimeCnt == 64'd0 && TimeCmp == '1 && !MsipBit && !MTimerIrq && !MSoftIrq)
        else uvm_report_error("SVA_CLINT", "Reset values wrong");
    a_reset_cover: cover property (disable iff (rst === 1'bx) !rst ##1 !rst && TimeCnt == 64'd0 && TimeCmp == '1 && !MsipBit && !MTimerIrq && !MSoftIrq);

    // ── Interrupt outputs ──────────────────────────────────────────────────────
    a_irq: assert property (MTimerIrq == (TimeCnt >= TimeCmp))
        else uvm_report_error("SVA_CLINT", "MTimerIrq != (mtime >= mtimecmp)");
    a_irq_cover: cover property (MTimerIrq == (TimeCnt >= TimeCmp));
    c_irq_high: cover property (MTimerIrq && TimeCnt != TimeCmp);       // strictly greater
    c_irq_equal: cover property (TimeCnt == TimeCmp && MTimerIrq);      // >= includes equal
    c_irq_low: cover property (!MTimerIrq && TimeCnt + 64'd1 == TimeCmp);
    a_soft: assert property (MSoftIrq == MsipBit)
        else uvm_report_error("SVA_CLINT", "MSoftIrq != msip");
    a_soft_cover: cover property (MSoftIrq == MsipBit);
    c_soft_high: cover property (MSoftIrq);

    // ── APB4 port ────────────────────────────────────────────────────────────────
    a_port: assert property (PReady && !PSlvErr)
        else uvm_report_error("SVA_CLINT", "PReady must be 1 and PSlvErr 0");
    a_port_cover: cover property (PSel && PEnable && PReady && !PSlvErr);

    // ── mtime counting ──────────────────────────────────────────────────────────────
    a_step: assert property (!TimeWr |=> (TimeCnt - $past(TimeCnt)) <= 64'd1)
        else uvm_report_error("SVA_CLINT", "mtime stepped by more than 1 (or went backwards) without a write");
    a_step_cover: cover property (!TimeWr ##1 (TimeCnt - $past(TimeCnt)) == 64'd1);
    a_div: assert property ((!TimeWr)[*TIMEBASE_DIV] |=> TimeCnt == $past(TimeCnt, TIMEBASE_DIV) + 64'd1)
        else uvm_report_error("SVA_CLINT", "mtime did not step by exactly 1 in TIMEBASE_DIV clocks");
    a_div_cover: cover property ((!TimeWr)[*TIMEBASE_DIV] ##1 TimeCnt == $past(TimeCnt, TIMEBASE_DIV) + 64'd1);
    c_wrap: cover property (!TimeWr ##1 $past(TimeCnt[31:0]) == 32'hFFFF_FFFF && TimeCnt[31:0] == 32'h0 && TimeCnt[63:32] == $past(TimeCnt[63:32]) + 32'd1);

    // ── Byte strobes: strobed bytes take the data, the others keep their value ─────────
    for (genvar b = 0; b < 4; b++)
    begin:strb
        a_cmp_lo_take: assert property (CmpLoWr && PStrb[b] |=> TimeCmp[8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp lo strobed byte not written");
        a_cmp_lo_take_cover: cover property (CmpLoWr && PStrb[b] ##1 TimeCmp[8*b +: 8] == $past(PWData[8*b +: 8]));
        a_cmp_lo_keep: assert property (CmpLoWr && !PStrb[b] |=> TimeCmp[8*b +: 8] == $past(TimeCmp[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp lo unstrobed byte changed");
        a_cmp_lo_keep_cover: cover property (CmpLoWr && !PStrb[b] ##1 TimeCmp[8*b +: 8] == $past(TimeCmp[8*b +: 8]));
        a_cmp_hi_take: assert property (CmpHiWr && PStrb[b] |=> TimeCmp[32 + 8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp hi strobed byte not written");
        a_cmp_hi_take_cover: cover property (CmpHiWr && PStrb[b] ##1 TimeCmp[32 + 8*b +: 8] == $past(PWData[8*b +: 8]));
        a_cmp_hi_keep: assert property (CmpHiWr && !PStrb[b] |=> TimeCmp[32 + 8*b +: 8] == $past(TimeCmp[32 + 8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp hi unstrobed byte changed");
        a_cmp_hi_keep_cover: cover property (CmpHiWr && !PStrb[b] ##1 TimeCmp[32 + 8*b +: 8] == $past(TimeCmp[32 + 8*b +: 8]));
        a_time_lo_take: assert property (TimeLoWr && PStrb[b] |=> TimeCnt[8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime lo strobed byte not written");
        a_time_lo_take_cover: cover property (TimeLoWr && PStrb[b] ##1 TimeCnt[8*b +: 8] == $past(PWData[8*b +: 8]));
        a_time_lo_keep: assert property (TimeLoWr && !PStrb[b] |=> TimeCnt[8*b +: 8] == $past(TimeCnt[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime lo unstrobed byte changed");
        a_time_lo_keep_cover: cover property (TimeLoWr && !PStrb[b] ##1 TimeCnt[8*b +: 8] == $past(TimeCnt[8*b +: 8]));
        a_time_hi_take: assert property (TimeHiWr && PStrb[b] |=> TimeCnt[32 + 8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime hi strobed byte not written");
        a_time_hi_take_cover: cover property (TimeHiWr && PStrb[b] ##1 TimeCnt[32 + 8*b +: 8] == $past(PWData[8*b +: 8]));
        a_time_hi_keep: assert property (TimeHiWr && !PStrb[b] |=> TimeCnt[32 + 8*b +: 8] == $past(TimeCnt[32 + 8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime hi unstrobed byte changed");
        a_time_hi_keep_cover: cover property (TimeHiWr && !PStrb[b] ##1 TimeCnt[32 + 8*b +: 8] == $past(TimeCnt[32 + 8*b +: 8]));
    end

    // msip: bit 0 lives in byte 0
    a_msip_take: assert property (MsipWr && PStrb[0] |=> MsipBit == $past(PWData[0]))
        else uvm_report_error("SVA_CLINT", "msip strobed byte not written");
    a_msip_take_cover: cover property (MsipWr && PStrb[0] ##1 MsipBit == $past(PWData[0]));
    a_msip_keep: assert property (MsipWr && !PStrb[0] |=> MsipBit == $past(MsipBit))
        else uvm_report_error("SVA_CLINT", "msip changed by a write without byte 0");
    a_msip_keep_cover: cover property (MsipWr && !PStrb[0] ##1 MsipBit == $past(MsipBit));

    // ── Registers change only by a write to them ─────────────────────────────────────────
    a_hold_msip: assert property (!MsipWr |=> $stable(MsipBit))
        else uvm_report_error("SVA_CLINT", "msip changed without a write");
    a_hold_msip_cover: cover property (!MsipWr ##1 $stable(MsipBit));
    a_hold_cmp_lo: assert property (!CmpLoWr |=> $stable(TimeCmp[31:0]))
        else uvm_report_error("SVA_CLINT", "mtimecmp lo changed without a write");
    a_hold_cmp_lo_cover: cover property (!CmpLoWr ##1 $stable(TimeCmp[31:0]));
    a_hold_cmp_hi: assert property (!CmpHiWr |=> $stable(TimeCmp[63:32]))
        else uvm_report_error("SVA_CLINT", "mtimecmp hi changed without a write");
    a_hold_cmp_hi_cover: cover property (!CmpHiWr ##1 $stable(TimeCmp[63:32]));

    // ── Offsets with no register: read 0, writes ignored ────────────────────────────────────
    a_unmapped_read: assert property (Access && !PWrite && Unmapped |-> PRData == 32'h0)
        else uvm_report_error("SVA_CLINT", "unmapped offset did not read 0");
    a_unmapped_read_cover: cover property (Access && !PWrite && Unmapped && PRData == 32'h0);
    a_unmapped_write: assert property (Access && PWrite && Unmapped |=> $stable(MsipBit) && $stable(TimeCmp))
        else uvm_report_error("SVA_CLINT", "write to an unmapped offset changed a register");
    a_unmapped_write_cover: cover property (Access && PWrite && Unmapped ##1 $stable(MsipBit) && $stable(TimeCmp));
    a_msip_upper: assert property (Access && !PWrite && PAddr == 16'h0000 |-> PRData[31:1] == '0)
        else uvm_report_error("SVA_CLINT", "msip bits 31:1 must read 0");
    a_msip_upper_cover: cover property (Access && !PWrite && PAddr == 16'h0000 && PRData[31:1] == '0);

endmodule
