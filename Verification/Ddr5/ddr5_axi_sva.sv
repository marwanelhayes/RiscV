import uvm_pkg::*;

// Instantiated in ddr5_top and ddr5_trace_top on the AXI port.
module ddr5_axi_sva
#(
    parameter int DATA_WIDTH = 64,
    parameter int ID_WIDTH   = 4
)
(
    input logic                    clk,
    input logic                    rst,

    input logic [ID_WIDTH-1:0]     AWId,
    input logic [31:0]             AWAddr,
    input logic [7:0]              AWLen,
    input logic [2:0]              AWSize,
    input logic [1:0]              AWBurst,
    input logic                    AWValid,
    input logic                    AWReady,

    input logic [DATA_WIDTH-1:0]   WData,
    input logic [DATA_WIDTH/8-1:0] WStrb,
    input logic                    WLast,
    input logic                    WValid,
    input logic                    WReady,

    input logic [ID_WIDTH-1:0]     BId,
    input logic [1:0]              BResp,
    input logic                    BValid,
    input logic                    BReady,

    input logic [ID_WIDTH-1:0]     ARId,
    input logic [31:0]             ARAddr,
    input logic [7:0]              ARLen,
    input logic [2:0]              ARSize,
    input logic [1:0]              ARBurst,
    input logic                    ARValid,
    input logic                    ARReady,

    input logic [ID_WIDTH-1:0]     RId,
    input logic [DATA_WIDTH-1:0]   RData,
    input logic [1:0]              RResp,
    input logic                    RLast,
    input logic                    RValid,
    input logic                    RReady
);

    localparam logic [1:0] FIXED = 2'b00;
    localparam logic [1:0] INCR  = 2'b01;
    localparam logic [1:0] WRAP  = 2'b10;

    int unsigned AwCnt;
    int unsigned WlCnt;
    int unsigned BCnt;
    int unsigned ArCnt;
    int unsigned RCnt;
    int unsigned WBeats;
    int unsigned RBeats;
    logic [7:0]  AwLenQ [$];
    logic [7:0]  ArLenQ [$];
    int unsigned WBeatQ [$];

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Returns 1 when an INCR burst leaves the 4KB page of its start address.
    function automatic bit crosses_4k(logic [31:0] addr, logic [7:0] len, logic [2:0] size, logic [1:0] burst);
        longint unsigned bytes;
        longint unsigned last;
        bytes = 64'd1 << size;
        last  = (addr / bytes) * bytes + bytes * (64'(len) + 64'd1) - 64'd1;
        return (burst == INCR) && ((last >> 12) != (64'(addr) >> 12));
    endfunction:crosses_4k

    // Returns 1 when a WRAP length is 2, 4, 8 or 16.
    function automatic bit wrap_len_ok(logic [7:0] len);
        return len inside {8'd1, 8'd3, 8'd7, 8'd15};
    endfunction:wrap_len_ok

    // Returns 1 when an address is aligned to the transfer size.
    function automatic bit aligned(logic [31:0] addr, logic [2:0] size);
        return (addr % (32'd1 << size)) == 32'd0;
    endfunction:aligned

    // Counts the open transactions and checks the position of RLAST and WLAST.
    always @(posedge clk or negedge rst)
    begin
        if (rst !== 1'b1)
        begin
            AwCnt  <= 0;
            WlCnt  <= 0;
            BCnt   <= 0;
            ArCnt  <= 0;
            RCnt   <= 0;
            WBeats = 0;
            RBeats = 0;
            AwLenQ.delete();
            ArLenQ.delete();
            WBeatQ.delete();
        end
        else
        begin
            if (RValid && RReady && (ArLenQ.size() > 0))
            begin
                // Checks that RLAST marks exactly the last read transfer.
                a_axi_rlast_position: assert (RLast == (RBeats == ArLenQ[0]))
                    else uvm_report_error("DDR5_AXI_RLAST_POSITION", "RLAST does not match ARLEN");
                // Covers a last read transfer.
                a_axi_rlast_position_cover: cover (RLast && (RBeats == ArLenQ[0]));
                if (RLast || (RBeats == ArLenQ[0]))
                begin
                    void'(ArLenQ.pop_front());
                    RBeats = 0;
                    RCnt   <= RCnt + 1;
                end
                else
                begin
                    RBeats++;
                end
            end
            if (ARValid && ARReady)
            begin
                ArLenQ.push_back(ARLen);
                ArCnt <= ArCnt + 1;
            end
            if (AWValid && AWReady)
            begin
                AwLenQ.push_back(AWLen);
                AwCnt <= AwCnt + 1;
            end
            if (WValid && WReady)
            begin
                WBeats++;
                if (WLast)
                begin
                    WBeatQ.push_back(WBeats);
                    WBeats = 0;
                    WlCnt  <= WlCnt + 1;
                end
            end
            if ((AwLenQ.size() > 0) && (WBeatQ.size() > 0))
            begin
                // Checks that WLAST marks exactly the last write transfer.
                a_axi_m_wlast_position: assert (WBeatQ[0] == (32'(AwLenQ[0]) + 32'd1))
                    else uvm_report_error("DDR5_AXI_M_WLAST_POSITION", "WLAST does not match AWLEN");
                // Covers a write burst of the announced length.
                a_axi_m_wlast_position_cover: cover (WBeatQ[0] == (32'(AwLenQ[0]) + 32'd1));
                void'(AwLenQ.pop_front());
                void'(WBeatQ.pop_front());
            end
            else if (AwLenQ.size() > 0)
            begin
                // Checks that no write burst runs past its length without WLAST.
                a_axi_m_wlast_missing: assert (WBeats <= 32'(AwLenQ[0]))
                    else uvm_report_error("DDR5_AXI_M_WLAST_POSITION", "WLAST is missing on the last transfer");
                // Covers a write burst that waits for more transfers.
                a_axi_m_wlast_missing_cover: cover (WBeats <= 32'(AwLenQ[0]));
            end
            if (BValid && BReady)
            begin
                BCnt <= BCnt + 1;
            end
        end
    end

    // Checks that BVALID holds until BREADY.
    a_axi_bvalid_drop: assert property (BValid && !BReady |=> BValid)
        else uvm_report_error("DDR5_AXI_BVALID_DROP", "BVALID fell before BREADY");
    // Covers a held BVALID.
    a_axi_bvalid_drop_cover: cover property (BValid && !BReady |=> BValid);

    // Checks that RVALID holds until RREADY.
    a_axi_rvalid_drop: assert property (RValid && !RReady |=> RValid)
        else uvm_report_error("DDR5_AXI_RVALID_DROP", "RVALID fell before RREADY");
    // Covers a held RVALID.
    a_axi_rvalid_drop_cover: cover property (RValid && !RReady |=> RValid);

    // Checks that the write response is stable while it waits.
    a_axi_b_payload_change: assert property ((BValid && !BReady) ##1 BValid |-> $stable({BId, BResp}))
        else uvm_report_error("DDR5_AXI_B_PAYLOAD_CHANGE", "BID or BRESP changed while BVALID waited");
    // Covers a stable held write response.
    a_axi_b_payload_change_cover: cover property ((BValid && !BReady) ##1 BValid);

    // Checks that the read data channel is stable while it waits.
    a_axi_r_payload_change: assert property ((RValid && !RReady) ##1 RValid |-> $stable({RId, RData, RResp, RLast}))
        else uvm_report_error("DDR5_AXI_R_PAYLOAD_CHANGE", "read channel changed while RVALID waited");
    // Covers a stable held read transfer.
    a_axi_r_payload_change_cover: cover property ((RValid && !RReady) ##1 RValid);

    // Checks that a write response follows its address and its last data.
    a_axi_bvalid_before_wlast: assert property (BValid |-> (BCnt < AwCnt) && (BCnt < WlCnt))
        else uvm_report_error("DDR5_AXI_BVALID_BEFORE_WLAST", "BVALID without a complete write");
    // Covers a response of a complete write.
    a_axi_bvalid_before_wlast_cover: cover property (BValid && (BCnt < AwCnt) && (BCnt < WlCnt));

    // Checks that read data follows an accepted read address.
    a_axi_rvalid_no_request: assert property (RValid |-> RCnt < ArCnt)
        else uvm_report_error("DDR5_AXI_RVALID_NO_REQUEST", "RVALID without an open read");
    // Covers read data of an open read.
    a_axi_rvalid_no_request_cover: cover property (RValid && (RCnt < ArCnt));

    // Checks that no VALID is high in reset.
    a_axi_valid_in_reset: assert property (@(posedge clk) disable iff (1'b0)
        (rst === 1'b0) |-> (AWValid !== 1'b1) && (WValid !== 1'b1) && (BValid !== 1'b1) && (ARValid !== 1'b1) && (RValid !== 1'b1))
        else uvm_report_error("DDR5_AXI_VALID_IN_RESET", "a VALID signal is high in reset");
    // Covers a clock in reset.
    a_axi_valid_in_reset_cover: cover property (@(posedge clk) disable iff (1'b0) rst === 1'b0);

    // Checks that AWVALID holds until AWREADY.
    a_axi_m_awvalid_drop: assert property (AWValid && !AWReady |=> AWValid)
        else uvm_report_error("DDR5_AXI_M_AWVALID_DROP", "AWVALID fell before AWREADY");
    // Covers a held AWVALID.
    a_axi_m_awvalid_drop_cover: cover property (AWValid && !AWReady |=> AWValid);

    // Checks that ARVALID holds until ARREADY.
    a_axi_m_arvalid_drop: assert property (ARValid && !ARReady |=> ARValid)
        else uvm_report_error("DDR5_AXI_M_ARVALID_DROP", "ARVALID fell before ARREADY");
    // Covers a held ARVALID.
    a_axi_m_arvalid_drop_cover: cover property (ARValid && !ARReady |=> ARValid);

    // Checks that WVALID holds until WREADY.
    a_axi_m_wvalid_drop: assert property (WValid && !WReady |=> WValid)
        else uvm_report_error("DDR5_AXI_M_WVALID_DROP", "WVALID fell before WREADY");
    // Covers a held WVALID.
    a_axi_m_wvalid_drop_cover: cover property (WValid && !WReady |=> WValid);

    // Checks that the write address is stable while it waits.
    a_axi_m_aw_payload_change: assert property ((AWValid && !AWReady) ##1 AWValid |-> $stable({AWId, AWAddr, AWLen, AWSize, AWBurst}))
        else uvm_report_error("DDR5_AXI_M_AW_PAYLOAD_CHANGE", "write address changed while AWVALID waited");
    // Covers a held write address.
    a_axi_m_aw_payload_change_cover: cover property ((AWValid && !AWReady) ##1 AWValid);

    // Checks that the read address is stable while it waits.
    a_axi_m_ar_payload_change: assert property ((ARValid && !ARReady) ##1 ARValid |-> $stable({ARId, ARAddr, ARLen, ARSize, ARBurst}))
        else uvm_report_error("DDR5_AXI_M_AR_PAYLOAD_CHANGE", "read address changed while ARVALID waited");
    // Covers a held read address.
    a_axi_m_ar_payload_change_cover: cover property ((ARValid && !ARReady) ##1 ARValid);

    // Checks that the write data is stable while it waits.
    a_axi_m_w_payload_change: assert property ((WValid && !WReady) ##1 WValid |-> $stable({WData, WStrb, WLast}))
        else uvm_report_error("DDR5_AXI_M_W_PAYLOAD_CHANGE", "write data changed while WVALID waited");
    // Covers held write data.
    a_axi_m_w_payload_change_cover: cover property ((WValid && !WReady) ##1 WValid);

    // Checks that a write burst stays inside a 4KB page.
    a_axi_m_cross_4k_aw: assert property (AWValid |-> !crosses_4k(AWAddr, AWLen, AWSize, AWBurst))
        else uvm_report_error("DDR5_AXI_M_CROSS_4K", "write burst crosses a 4KB boundary");
    // Covers a write burst inside its page.
    a_axi_m_cross_4k_aw_cover: cover property (AWValid && !crosses_4k(AWAddr, AWLen, AWSize, AWBurst));

    // Checks that a read burst stays inside a 4KB page.
    a_axi_m_cross_4k_ar: assert property (ARValid |-> !crosses_4k(ARAddr, ARLen, ARSize, ARBurst))
        else uvm_report_error("DDR5_AXI_M_CROSS_4K", "read burst crosses a 4KB boundary");
    // Covers a read burst inside its page.
    a_axi_m_cross_4k_ar_cover: cover property (ARValid && !crosses_4k(ARAddr, ARLen, ARSize, ARBurst));

    // Checks the length of a WRAP write.
    a_axi_m_wrap_length_aw: assert property (AWValid && (AWBurst == WRAP) |-> wrap_len_ok(AWLen))
        else uvm_report_error("DDR5_AXI_M_WRAP_LENGTH", "illegal WRAP write length");
    // Covers a WRAP write of legal length.
    a_axi_m_wrap_length_aw_cover: cover property (AWValid && (AWBurst == WRAP) && wrap_len_ok(AWLen));

    // Checks the length of a WRAP read.
    a_axi_m_wrap_length_ar: assert property (ARValid && (ARBurst == WRAP) |-> wrap_len_ok(ARLen))
        else uvm_report_error("DDR5_AXI_M_WRAP_LENGTH", "illegal WRAP read length");
    // Covers a WRAP read of legal length.
    a_axi_m_wrap_length_ar_cover: cover property (ARValid && (ARBurst == WRAP) && wrap_len_ok(ARLen));

    // Checks the alignment of a WRAP write.
    a_axi_m_wrap_align_aw: assert property (AWValid && (AWBurst == WRAP) |-> aligned(AWAddr, AWSize))
        else uvm_report_error("DDR5_AXI_M_WRAP_ALIGN", "unaligned WRAP write address");
    // Covers an aligned WRAP write.
    a_axi_m_wrap_align_aw_cover: cover property (AWValid && (AWBurst == WRAP) && aligned(AWAddr, AWSize));

    // Checks the alignment of a WRAP read.
    a_axi_m_wrap_align_ar: assert property (ARValid && (ARBurst == WRAP) |-> aligned(ARAddr, ARSize))
        else uvm_report_error("DDR5_AXI_M_WRAP_ALIGN", "unaligned WRAP read address");
    // Covers an aligned WRAP read.
    a_axi_m_wrap_align_ar_cover: cover property (ARValid && (ARBurst == WRAP) && aligned(ARAddr, ARSize));

    // Checks the length of a FIXED write.
    a_axi_m_fixed_length_aw: assert property (AWValid && (AWBurst == FIXED) |-> AWLen <= 8'd15)
        else uvm_report_error("DDR5_AXI_M_FIXED_LENGTH", "FIXED write longer than 16 transfers");
    // Covers a FIXED write of legal length.
    a_axi_m_fixed_length_aw_cover: cover property (AWValid && (AWBurst == FIXED) && (AWLen <= 8'd15));

    // Checks the length of a FIXED read.
    a_axi_m_fixed_length_ar: assert property (ARValid && (ARBurst == FIXED) |-> ARLen <= 8'd15)
        else uvm_report_error("DDR5_AXI_M_FIXED_LENGTH", "FIXED read longer than 16 transfers");
    // Covers a FIXED read of legal length.
    a_axi_m_fixed_length_ar_cover: cover property (ARValid && (ARBurst == FIXED) && (ARLen <= 8'd15));

endmodule
