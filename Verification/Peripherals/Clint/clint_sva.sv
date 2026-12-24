import shared_pkg::*;
import uvm_pkg::*;

// Used by clint_top via bind clint as ClintSva.
module clint_sva
(
    input logic         clk,
    input logic         rst, rtc_i, PSplit,
    input logic [2:0]   RtcSync,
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
    default disable iff ($sampled(rst) !== 1'b1);

    logic Access, MsipWr, CmpLoWr, CmpHiWr, TimeLoWr, TimeHiWr, TimeWr, Unmapped;
    // Decodes the APB access type and the unmapped offset flag.
    always_comb
    begin
        Access   = PSel && PEnable;
        MsipWr   = Access && PWrite && PAddr == 16'h0000;
        CmpLoWr  = Access && !PSplit && PWrite && PAddr == 16'h4000;
        CmpHiWr  = Access && PWrite && PAddr == 16'h4004;
        TimeLoWr = Access && !PSplit && PWrite && PAddr == 16'hBFF8;
        TimeHiWr = Access && PWrite && PAddr == 16'hBFFC;
        TimeWr   = TimeLoWr || TimeHiWr;
        Unmapped = !(PAddr inside {16'h0000, 16'h4000, 16'h4004, 16'hBFF8, 16'hBFFC});
    end

    // Checks that reset clears mtime, msip and both interrupts and sets mtimecmp to all ones.
    a_reset: assert property (disable iff (rst === 1'bx) !rst |-> TimeCnt == 64'd0 && TimeCmp == '1 && !MsipBit && !MTimerIrq && !MSoftIrq)
        else uvm_report_error("SVA_CLINT", "Reset values wrong");
    // Covers that the reset values hold for two consecutive cycles.
    a_reset_cover: cover property (disable iff (rst === 1'bx) !rst ##1 !rst && TimeCnt == 64'd0 && TimeCmp == '1 && !MsipBit && !MTimerIrq && !MSoftIrq);

    // Checks that MTimerIrq equals the unsigned compare of mtime against mtimecmp.
    a_irq: assert property (MTimerIrq == (TimeCnt >= TimeCmp))
        else uvm_report_error("SVA_CLINT", "MTimerIrq != (mtime >= mtimecmp)");
    // Covers that MTimerIrq equals the unsigned compare of mtime against mtimecmp.
    a_irq_cover: cover property (MTimerIrq == (TimeCnt >= TimeCmp));
    // Covers that the interrupt is high while mtime exceeds mtimecmp.
    c_irq_high: cover property (MTimerIrq && TimeCnt != TimeCmp);
    // Covers that the interrupt is high while mtime equals mtimecmp.
    c_irq_equal: cover property (TimeCnt == TimeCmp && MTimerIrq);
    // Covers that the interrupt is still low one count before mtime reaches mtimecmp.
    c_irq_low: cover property (!MTimerIrq && TimeCnt + 64'd1 == TimeCmp);
    // Checks that MSoftIrq equals msip.
    a_soft: assert property (MSoftIrq == MsipBit)
        else uvm_report_error("SVA_CLINT", "MSoftIrq != msip");
    // Covers that MSoftIrq equals msip.
    a_soft_cover: cover property (MSoftIrq == MsipBit);
    // Covers that the software interrupt is high.
    c_soft_high: cover property (MSoftIrq);

    // Checks that the APB port is always ready and never signals an error.
    a_port: assert property (PReady && !PSlvErr)
        else uvm_report_error("SVA_CLINT", "PReady must be 1 and PSlvErr 0");
    // Covers an APB access with the port ready and without error.
    a_port_cover: cover property (PSel && PEnable && PReady && !PSlvErr);

    // Checks that mtime advances by at most one without a write to it.
    a_step: assert property (!TimeWr |=> (TimeCnt - $past(TimeCnt)) <= 64'd1)
        else uvm_report_error("SVA_CLINT", "mtime stepped by more than 1 (or went backwards) without a write");
    // Covers that mtime advances by at most one without a write to it.
    a_step_cover: cover property (!TimeWr ##1 (TimeCnt - $past(TimeCnt)) == 64'd1);
    logic [2:0] rtc_history;
    // Keeps the last three samples of rtc_i.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
            rtc_history <= '1;
        else
            rtc_history <= {rtc_history[1:0], rtc_i};
    end
    // Checks that the RTC synchronizer resets to all ones.
    a_rtc_reset: assert property (disable iff (rst === 1'bx) !rst |-> RtcSync == 3'b111)
        else uvm_report_error("SVA_CLINT", "RTC synchronizer reset mismatch");
    // Covers the reset value of the RTC synchronizer.
    a_rtc_reset_cover: cover property (disable iff (rst === 1'bx) !rst && RtcSync == 3'b111);
    // Checks that mtime increments exactly on a sampled RTC rising edge when it is not written.
    a_div: assert property (!TimeWr |=> TimeCnt == $past(TimeCnt) + 64'($past(rtc_history[2:1]) == 2'b01))
        else uvm_report_error("SVA_CLINT", "mtime did not follow the sampled RTC rising edge");
    // Covers that mtime increments exactly on a sampled RTC rising edge when it is not written.
    a_div_cover: cover property (!TimeWr && rtc_history[2:1] == 2'b01 ##1 TimeCnt == $past(TimeCnt) + 64'd1);
    // Checks that a staged split write to the low compare word leaves the live mtimecmp unchanged.
    a_snap_write: assert property (Access && PSplit && PWrite && PAddr == 16'h4000 |=> $stable(TimeCmp))
        else uvm_report_error("SVA_CLINT", "split low word changed the live compare");
    // Covers a staged split write to the low compare word.
    a_snap_write_cover: cover property (Access && PSplit && PWrite && PAddr == 16'h4000);
    // Covers a carry from the low word of mtime into the high word.
    c_wrap: cover property (!TimeWr ##1 $past(TimeCnt[31:0]) == 32'hFFFF_FFFF && TimeCnt[31:0] == 32'h0 && TimeCnt[63:32] == $past(TimeCnt[63:32]) + 32'd1);
    // Covers mtime counting from all ones to zero.
    c_wrap_full: cover property (!TimeWr ##1 $past(TimeCnt) == '1 && TimeCnt == 64'd0);

    logic [31:0] time_snap;
    // Keeps the high word of mtime seen by a split low read.
    always_ff @(posedge clk)
    begin
        if (Access && PSplit && !PWrite && PAddr == 16'hBFF8)
            time_snap <= TimeCnt[63:32];
    end
    // Checks that a split high read returns the high word captured by the split low read.
    a_snap_read: assert property (Access && PSplit && !PWrite && PAddr == 16'hBFFC |-> PRData == time_snap)
        else uvm_report_error("SVA_CLINT", "split high read differs from the captured high word");
    // Covers a split high read returning the captured high word.
    a_snap_read_cover: cover property (Access && PSplit && !PWrite && PAddr == 16'hBFFC && PRData == time_snap);
    // Covers a split high read after the live high word has moved on.
    c_snap_carry: cover property (Access && PSplit && !PWrite && PAddr == 16'hBFFC && time_snap != TimeCnt[63:32]);

    // Covers a reset release with rtc_i high.
    c_release_rtc_high: cover property (disable iff (rst === 1'bx) !rst ##1 rst && rtc_i);
    // Covers a reset release with rtc_i low.
    c_release_rtc_low: cover property (disable iff (rst === 1'bx) !rst ##1 rst && !rtc_i);

    for (genvar b = 0; b < 4; b++)
    begin:strb
        // Checks that a strobed byte of mtimecmp low takes the written data byte.
        a_cmp_lo_take: assert property (CmpLoWr && PStrb[b] |=> TimeCmp[8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp lo strobed byte not written");
        // Covers that a strobed byte of mtimecmp low takes the written data byte.
        a_cmp_lo_take_cover: cover property (CmpLoWr && PStrb[b] ##1 TimeCmp[8*b +: 8] == $past(PWData[8*b +: 8]));
        // Checks that an unstrobed byte of mtimecmp low keeps its value.
        a_cmp_lo_keep: assert property (CmpLoWr && !PStrb[b] |=> TimeCmp[8*b +: 8] == $past(TimeCmp[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp lo unstrobed byte changed");
        // Covers that an unstrobed byte of mtimecmp low keeps its value.
        a_cmp_lo_keep_cover: cover property (CmpLoWr && !PStrb[b] ##1 TimeCmp[8*b +: 8] == $past(TimeCmp[8*b +: 8]));
        // Checks that a strobed byte of mtimecmp high takes the written data byte.
        a_cmp_hi_take: assert property (CmpHiWr && PStrb[b] |=> TimeCmp[32 + 8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp hi strobed byte not written");
        // Covers that a strobed byte of mtimecmp high takes the written data byte.
        a_cmp_hi_take_cover: cover property (CmpHiWr && PStrb[b] ##1 TimeCmp[32 + 8*b +: 8] == $past(PWData[8*b +: 8]));
        // Checks that an unstrobed byte of mtimecmp high keeps its value.
        a_cmp_hi_keep: assert property (CmpHiWr && !PStrb[b] |=> TimeCmp[32 + 8*b +: 8] == $past(TimeCmp[32 + 8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtimecmp hi unstrobed byte changed");
        // Covers that an unstrobed byte of mtimecmp high keeps its value.
        a_cmp_hi_keep_cover: cover property (CmpHiWr && !PStrb[b] ##1 TimeCmp[32 + 8*b +: 8] == $past(TimeCmp[32 + 8*b +: 8]));
        // Checks that a strobed byte of mtime low takes the written data byte.
        a_time_lo_take: assert property (TimeLoWr && PStrb[b] |=> TimeCnt[8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime lo strobed byte not written");
        // Covers that a strobed byte of mtime low takes the written data byte.
        a_time_lo_take_cover: cover property (TimeLoWr && PStrb[b] ##1 TimeCnt[8*b +: 8] == $past(PWData[8*b +: 8]));
        // Checks that an unstrobed byte of mtime low keeps its value.
        a_time_lo_keep: assert property (TimeLoWr && !PStrb[b] |=> TimeCnt[8*b +: 8] == $past(TimeCnt[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime lo unstrobed byte changed");
        // Covers that an unstrobed byte of mtime low keeps its value.
        a_time_lo_keep_cover: cover property (TimeLoWr && !PStrb[b] ##1 TimeCnt[8*b +: 8] == $past(TimeCnt[8*b +: 8]));
        // Checks that a strobed byte of mtime high takes the written data byte.
        a_time_hi_take: assert property (TimeHiWr && PStrb[b] |=> TimeCnt[32 + 8*b +: 8] == $past(PWData[8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime hi strobed byte not written");
        // Covers that a strobed byte of mtime high takes the written data byte.
        a_time_hi_take_cover: cover property (TimeHiWr && PStrb[b] ##1 TimeCnt[32 + 8*b +: 8] == $past(PWData[8*b +: 8]));
        // Checks that an unstrobed byte of mtime high keeps its value.
        a_time_hi_keep: assert property (TimeHiWr && !PStrb[b] |=> TimeCnt[32 + 8*b +: 8] == $past(TimeCnt[32 + 8*b +: 8]))
            else uvm_report_error("SVA_CLINT", "mtime hi unstrobed byte changed");
        // Covers that an unstrobed byte of mtime high keeps its value.
        a_time_hi_keep_cover: cover property (TimeHiWr && !PStrb[b] ##1 TimeCnt[32 + 8*b +: 8] == $past(TimeCnt[32 + 8*b +: 8]));
    end

    // Checks that a write with strobe byte 0 stores bit 0 of the data in msip.
    a_msip_take: assert property (MsipWr && PStrb[0] |=> MsipBit == $past(PWData[0]))
        else uvm_report_error("SVA_CLINT", "msip strobed byte not written");
    // Covers that a write with strobe byte 0 stores bit 0 of the data in msip.
    a_msip_take_cover: cover property (MsipWr && PStrb[0] ##1 MsipBit == $past(PWData[0]));
    // Checks that a write without strobe byte 0 leaves msip unchanged.
    a_msip_keep: assert property (MsipWr && !PStrb[0] |=> MsipBit == $past(MsipBit))
        else uvm_report_error("SVA_CLINT", "msip changed by a write without byte 0");
    // Covers that a write without strobe byte 0 leaves msip unchanged.
    a_msip_keep_cover: cover property (MsipWr && !PStrb[0] ##1 MsipBit == $past(MsipBit));

    // Checks that msip changes only by a write to it.
    a_hold_msip: assert property (!MsipWr |=> $stable(MsipBit))
        else uvm_report_error("SVA_CLINT", "msip changed without a write");
    // Covers that msip changes only by a write to it.
    a_hold_msip_cover: cover property (!MsipWr ##1 $stable(MsipBit));
    // Checks that the low word of mtimecmp changes only by a write to it.
    a_hold_cmp_lo: assert property (!CmpLoWr && !(CmpHiWr && PSplit) |=> $stable(TimeCmp[31:0]))
        else uvm_report_error("SVA_CLINT", "mtimecmp lo changed without a write");
    // Covers that the low word of mtimecmp changes only by a write to it.
    a_hold_cmp_lo_cover: cover property (!CmpLoWr && !(CmpHiWr && PSplit) ##1 $stable(TimeCmp[31:0]));
    // Checks that the high word of mtimecmp changes only by a write to it.
    a_hold_cmp_hi: assert property (!CmpHiWr |=> $stable(TimeCmp[63:32]))
        else uvm_report_error("SVA_CLINT", "mtimecmp hi changed without a write");
    // Covers that the high word of mtimecmp changes only by a write to it.
    a_hold_cmp_hi_cover: cover property (!CmpHiWr ##1 $stable(TimeCmp[63:32]));

    // Checks that a read of an unmapped offset returns zero.
    a_unmapped_read: assert property (Access && !PWrite && Unmapped |-> PRData == 32'h0)
        else uvm_report_error("SVA_CLINT", "unmapped offset did not read 0");
    // Covers that a read of an unmapped offset returns zero.
    a_unmapped_read_cover: cover property (Access && !PWrite && Unmapped && PRData == 32'h0);
    // Checks that a write to an unmapped offset leaves msip and mtimecmp unchanged.
    a_unmapped_write: assert property (Access && PWrite && Unmapped |=> $stable(MsipBit) && $stable(TimeCmp))
        else uvm_report_error("SVA_CLINT", "write to an unmapped offset changed a register");
    // Covers that a write to an unmapped offset leaves msip and mtimecmp unchanged.
    a_unmapped_write_cover: cover property (Access && PWrite && Unmapped ##1 $stable(MsipBit) && $stable(TimeCmp));
    // Checks that a read of msip returns zero in bits 31:1.
    a_msip_upper: assert property (Access && !PWrite && PAddr == 16'h0000 |-> PRData[31:1] == '0)
        else uvm_report_error("SVA_CLINT", "msip bits 31:1 must read 0");
    // Covers that a read of msip returns zero in bits 31:1.
    a_msip_upper_cover: cover property (Access && !PWrite && PAddr == 16'h0000 && PRData[31:1] == '0);

endmodule
