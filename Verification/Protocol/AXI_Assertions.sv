import uvm_pkg::*;
import shared_pkg::*;

// Used by bus_top via bind on the decoder, DRAM, ROM and bridge AXI ports.
module AXI_Assertions #(
    parameter int  DATA_WIDTH   = 32,
    parameter int  ADDR_WIDTH   = 32,
    parameter int  AXI_SIZE     = 4,
    parameter bit  ALLOW_EXCLUSIVE_RESP = 1'b0,
    parameter bit  REQUIRE_NONZERO_WSTRB = 1'b0
)
(
    input   logic                  clk,
    input   logic                  rst,

    input   logic [ADDR_WIDTH-1:0] MAWAddr,
    input   logic [7:0]            MAWLen,
    input   logic [AXI_SIZE-1:0]   MAWSize,
    input   axi_burst_t            MAWBurst,
    input   logic                  MAWValid,
    input   logic                  MAWReady,

    input   logic [DATA_WIDTH-1:0] MWData,
    input   logic [(DATA_WIDTH/8)-1:0] MWStrb,
    input   logic                  MWLast,
    input   logic                  MWValid,
    input   logic                  MWReady,

    input   logic                  MBReady,
    input   axi_resp_t             MBResp,
    input   logic                  MBValid,

    input   logic [ADDR_WIDTH-1:0] MARAddr,
    input   logic [7:0]            MARLen,
    input   logic [AXI_SIZE-1:0]   MARSize,
    input   axi_burst_t            MARBurst,
    input   logic                  MARValid,
    input   logic                  MARReady,

    input   logic                  MRReady,
    input   logic [DATA_WIDTH-1:0] MRRData,
    input   axi_resp_t             MRRResp,
    input   logic                  MRRLast,
    input   logic                  MRRValid
);

    localparam int DATA_BYTES = DATA_WIDTH / 8;
    localparam int MAX_SIZE   = (DATA_BYTES > 1) ? $clog2(DATA_BYTES) : 0;

    logic [8:0] wr_beats_expected;
    logic [8:0] wr_beats_seen;
    logic       wr_addr_seen;
    logic       wr_data_done;

    logic [8:0] rd_beats_expected;
    logic [8:0] rd_beats_seen;
    logic       rd_data_active;

    // Returns 1 when the transfer size is known and within the data width.
    function automatic bit valid_size(input logic [AXI_SIZE-1:0] size);
        valid_size = (!$isunknown(size)) && (int'(size) <= MAX_SIZE);
    endfunction

    // Returns 1 for the FIXED, INCR and WRAP burst types.
    function automatic bit valid_burst(input axi_burst_t burst);
        valid_burst = (burst == FIXED) || (burst == INCR) || (burst == WRAP);
    endfunction

    // Returns 1 for the response encodings allowed on this interface.
    function automatic bit valid_resp(input axi_resp_t resp);
        valid_resp = (resp == AXI_OKAY) ||
                     (resp == AXI_SLVERR) ||
                     (resp == AXI_DECERR) ||
                     (ALLOW_EXCLUSIVE_RESP && (resp == AXI_EXOKAY));
    endfunction

    // Returns 1 when the length is a legal WRAP length of 2, 4, 8 or 16 beats.
    function automatic bit valid_wrap_len(input logic [7:0] len);
        valid_wrap_len = (len == 8'd1) ||
                         (len == 8'd3) ||
                         (len == 8'd7) ||
                         (len == 8'd15);
    endfunction

    // Returns 1 when the burst stays inside one 4 KB region.
    function automatic bit does_not_cross_4kb(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [7:0]            len,
        input logic [AXI_SIZE-1:0]   size,
        input axi_burst_t            burst
    );
        longint unsigned bytes;
        longint unsigned beats;
        longint unsigned first_addr;
        longint unsigned container_low;
        longint unsigned container_size;

        if($isunknown({addr, len, size, burst}))
            return 1'b0;

        bytes      = 64'd1 << int'(size);
        beats      = int'(len) + 1;
        first_addr = addr;
        // Computes the container of the burst for each burst type.
        case(burst)
            FIXED: begin
                container_low  = (first_addr / bytes) * bytes;
                container_size = bytes;
            end
            INCR: begin
                container_low  = (first_addr / bytes) * bytes;
                container_size = bytes * beats;
            end
            WRAP: begin
                container_size = bytes * beats;
                container_low  = (first_addr / container_size) * container_size;
            end
            default: return 1'b0;
        endcase
        does_not_cross_4kb = (container_low / 4096) ==
                             ((container_low + container_size - 1) / 4096);
    endfunction

    // Returns 1 when the address is aligned to the transfer size.
    function automatic bit aligned_to_transfer(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [AXI_SIZE-1:0]   size
    );
        int unsigned bytes;
        bytes = 1 << int'(size);
        aligned_to_transfer = (int'(addr) % bytes) == 0;
    endfunction

    // Checks that the AW payload holds while AWVALID waits for AWREADY.
    property p_aw_payload_stable;
        @(posedge clk) disable iff (!rst)
        (MAWValid && !MAWReady) |=> MAWValid &&
            $stable({MAWAddr, MAWLen, MAWSize, MAWBurst});
    endproperty

    // Checks that the W payload holds while WVALID waits for WREADY.
    property p_w_payload_stable;
        @(posedge clk) disable iff (!rst)
        (MWValid && !MWReady) |=> MWValid &&
            $stable({MWData, MWStrb, MWLast});
    endproperty

    // Checks that the B response holds while BVALID waits for BREADY.
    property p_b_payload_stable;
        @(posedge clk) disable iff (!rst)
        (MBValid && !MBReady) |=> MBValid && $stable(MBResp);
    endproperty

    // Checks that the AR payload holds while ARVALID waits for ARREADY.
    property p_ar_payload_stable;
        @(posedge clk) disable iff (!rst)
        (MARValid && !MARReady) |=> MARValid &&
            $stable({MARAddr, MARLen, MARSize, MARBurst});
    endproperty

    // Checks that the R payload holds while RVALID waits for RREADY.
    property p_r_payload_stable;
        @(posedge clk) disable iff (!rst)
        (MRRValid && !MRReady) |=> MRRValid &&
            $stable({MRRData, MRRResp, MRRLast});
    endproperty

    // Checks the AW payload stability rule on every clock.
    a_aw_payload_stable: assert property (p_aw_payload_stable)
        else uvm_report_error("SVA_AXI", "AXI AW payload changed before AWREADY");
    // Covers an AW payload held while AWREADY is low.
    a_aw_payload_stable_cover: cover property (p_aw_payload_stable);

    // Checks the W payload stability rule on every clock.
    a_w_payload_stable: assert property (p_w_payload_stable)
        else uvm_report_error("SVA_AXI", "AXI W payload changed before WREADY");
    // Covers a W payload held while WREADY is low.
    a_w_payload_stable_cover: cover property (p_w_payload_stable);

    // Checks the B response stability rule on every clock.
    a_b_payload_stable: assert property (p_b_payload_stable)
        else uvm_report_error("SVA_AXI", "AXI B payload changed before BREADY");
    // Covers a B response held while BREADY is low.
    a_b_payload_stable_cover: cover property (p_b_payload_stable);

    // Checks the AR payload stability rule on every clock.
    a_ar_payload_stable: assert property (p_ar_payload_stable)
        else uvm_report_error("SVA_AXI", "AXI AR payload changed before ARREADY");
    // Covers an AR payload held while ARREADY is low.
    a_ar_payload_stable_cover: cover property (p_ar_payload_stable);

    // Checks the R payload stability rule on every clock.
    a_r_payload_stable: assert property (p_r_payload_stable)
        else uvm_report_error("SVA_AXI", "AXI R payload changed before RREADY");
    // Covers an R payload held while RREADY is low.
    a_r_payload_stable_cover: cover property (p_r_payload_stable);

    // Checks that the AW channel has no unknown bits while AWVALID is high.
    a_aw_known: assert property (@(posedge clk) disable iff (!rst)
        MAWValid |-> !$isunknown({MAWAddr, MAWLen, MAWSize, MAWBurst}))
        else uvm_report_error("SVA_AXI", "AXI AW channel contains X/Z while AWVALID is high");
    // Covers AWVALID with a fully known AW channel.
    a_aw_known_cover: cover property (@(posedge clk) disable iff (!rst)
        MAWValid |-> !$isunknown({MAWAddr, MAWLen, MAWSize, MAWBurst}));

    // Checks that the W channel has no unknown bits while WVALID is high.
    a_w_known: assert property (@(posedge clk) disable iff (!rst)
        MWValid |-> !$isunknown({MWData, MWStrb, MWLast}))
        else uvm_report_error("SVA_AXI", "AXI W channel contains X/Z while WVALID is high");
    // Covers WVALID with a fully known W channel.
    a_w_known_cover: cover property (@(posedge clk) disable iff (!rst)
        MWValid |-> !$isunknown({MWData, MWStrb, MWLast}));

    // Checks that the B channel has no unknown bits while BVALID is high.
    a_b_known: assert property (@(posedge clk) disable iff (!rst)
        MBValid |-> !$isunknown(MBResp))
        else uvm_report_error("SVA_AXI", "AXI B channel contains X/Z while BVALID is high");
    // Covers BVALID with a fully known response.
    a_b_known_cover: cover property (@(posedge clk) disable iff (!rst)
        MBValid |-> !$isunknown(MBResp));

    // Checks that the AR channel has no unknown bits while ARVALID is high.
    a_ar_known: assert property (@(posedge clk) disable iff (!rst)
        MARValid |-> !$isunknown({MARAddr, MARLen, MARSize, MARBurst}))
        else uvm_report_error("SVA_AXI", "AXI AR channel contains X/Z while ARVALID is high");
    // Covers ARVALID with a fully known AR channel.
    a_ar_known_cover: cover property (@(posedge clk) disable iff (!rst)
        MARValid |-> !$isunknown({MARAddr, MARLen, MARSize, MARBurst}));

    // Checks that the R channel has no unknown bits while RVALID is high.
    a_r_known: assert property (@(posedge clk) disable iff (!rst)
        MRRValid |-> !$isunknown({MRRData, MRRResp, MRRLast}))
        else uvm_report_error("SVA_AXI", "AXI R channel contains X/Z while RVALID is high");
    // Covers RVALID with a fully known R channel.
    a_r_known_cover: cover property (@(posedge clk) disable iff (!rst)
        MRRValid |-> !$isunknown({MRRData, MRRResp, MRRLast}));

    // Checks that no READY signal has unknown bits.
    a_ready_known: assert property (@(posedge clk) disable iff (!rst)
        !$isunknown({MAWReady, MWReady, MBReady, MARReady, MRReady}))
        else uvm_report_error("SVA_AXI", "AXI READY signal contains X/Z");
    // Covers a cycle with all READY signals known.
    a_ready_known_cover: cover property (@(posedge clk) disable iff (!rst)
        !$isunknown({MAWReady, MWReady, MBReady, MARReady, MRReady}));

    // Checks that an AW transfer has a legal size, burst, length, alignment and 4 KB boundary.
    a_aw_legal: assert property (@(posedge clk) disable iff (!rst)
        MAWValid |-> valid_size(MAWSize) &&
                     valid_burst(MAWBurst) &&
                     does_not_cross_4kb(MAWAddr, MAWLen, MAWSize, MAWBurst) &&
                     ((MAWBurst != FIXED) || (MAWLen <= 8'd15)) &&
                     ((MAWBurst != WRAP) ||
                        (valid_wrap_len(MAWLen) &&
                         aligned_to_transfer(MAWAddr, MAWSize))))
        else uvm_report_error("SVA_AXI", "AXI AW channel has illegal size, burst, length, alignment, or 4KB crossing");
    // Covers an AW transfer that meets every legality rule.
    a_aw_legal_cover: cover property (@(posedge clk) disable iff (!rst)
        MAWValid |-> valid_size(MAWSize) &&
                     valid_burst(MAWBurst) &&
                     does_not_cross_4kb(MAWAddr, MAWLen, MAWSize, MAWBurst) &&
                     ((MAWBurst != FIXED) || (MAWLen <= 8'd15)) &&
                     ((MAWBurst != WRAP) ||
                        (valid_wrap_len(MAWLen) &&
                         aligned_to_transfer(MAWAddr, MAWSize))));

    // Checks that an AR transfer has a legal size, burst, length, alignment and 4 KB boundary.
    a_ar_legal: assert property (@(posedge clk) disable iff (!rst)
        MARValid |-> valid_size(MARSize) &&
                     valid_burst(MARBurst) &&
                     does_not_cross_4kb(MARAddr, MARLen, MARSize, MARBurst) &&
                     ((MARBurst != FIXED) || (MARLen <= 8'd15)) &&
                     ((MARBurst != WRAP) ||
                        (valid_wrap_len(MARLen) &&
                         aligned_to_transfer(MARAddr, MARSize))))
        else uvm_report_error("SVA_AXI", "AXI AR channel has illegal size, burst, length, alignment, or 4KB crossing");
    // Covers an AR transfer that meets every legality rule.
    a_ar_legal_cover: cover property (@(posedge clk) disable iff (!rst)
        MARValid |-> valid_size(MARSize) &&
                     valid_burst(MARBurst) &&
                     does_not_cross_4kb(MARAddr, MARLen, MARSize, MARBurst) &&
                     ((MARBurst != FIXED) || (MARLen <= 8'd15)) &&
                     ((MARBurst != WRAP) ||
                        (valid_wrap_len(MARLen) &&
                         aligned_to_transfer(MARAddr, MARSize))));

    // Checks that B responses use a legal encoding.
    a_b_resp_legal: assert property (@(posedge clk) disable iff (!rst)
        MBValid |-> valid_resp(MBResp))
        else uvm_report_error("SVA_AXI", "AXI B channel has an illegal response encoding");
    // Covers a B response with a legal encoding.
    a_b_resp_legal_cover: cover property (@(posedge clk) disable iff (!rst)
        MBValid |-> valid_resp(MBResp));

    // Checks that R responses use a legal encoding.
    a_r_resp_legal: assert property (@(posedge clk) disable iff (!rst)
        MRRValid |-> valid_resp(MRRResp))
        else uvm_report_error("SVA_AXI", "AXI R channel has an illegal response encoding");
    // Covers an R response with a legal encoding.
    a_r_resp_legal_cover: cover property (@(posedge clk) disable iff (!rst)
        MRRValid |-> valid_resp(MRRResp));

    // Checks that BVALID is raised only after the write address and all write data are accepted.
    a_b_after_write: assert property (@(posedge clk) disable iff (!rst)
        MBValid |-> wr_addr_seen && wr_data_done)
        else uvm_report_error("SVA_AXI", "AXI BVALID asserted before both AW and the complete W burst were accepted");
    // Covers a write response after the complete write.
    a_b_after_write_cover: cover property (@(posedge clk) disable iff (!rst)
        MBValid && MBReady && wr_addr_seen && wr_data_done);

    // Checks that RVALID is raised only after an AR transfer is accepted.
    a_r_after_ar: assert property (@(posedge clk) disable iff (!rst)
        MRRValid |-> rd_data_active)
        else uvm_report_error("SVA_AXI", "AXI RVALID asserted before an AR transaction was accepted");
    // Covers a read beat after its address.
    a_r_after_ar_cover: cover property (@(posedge clk) disable iff (!rst)
        MRRValid && rd_data_active);

    // Tracks the outstanding write and read transactions and their beat counts.
    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            wr_beats_expected <= '0;
            wr_beats_seen     <= '0;
            wr_addr_seen      <= 1'b0;
            wr_data_done      <= 1'b0;
            rd_beats_expected <= '0;
            rd_beats_seen     <= '0;
            rd_data_active    <= 1'b0;
        end
        else
        begin
            if (MBValid && MBReady)
            begin
                wr_beats_expected <= '0;
                wr_beats_seen     <= '0;
                wr_addr_seen      <= 1'b0;
                wr_data_done      <= 1'b0;
            end

            if (MAWValid && MAWReady)
            begin
                // Checks that a new AW handshake happens only after the previous write response.
                assert (!wr_addr_seen || (MBValid && MBReady))
                    else uvm_report_error("SVA_AXI", "AXI AW handshake occurred while a write transaction is still outstanding");
                wr_beats_expected <= {1'b0, MAWLen} + 9'd1;
                wr_addr_seen      <= 1'b1;
                if (!(MBValid && MBReady))
                begin
                    // Checks that W beats accepted before AW do not exceed AWLEN plus one.
                    assert (wr_beats_seen <= ({1'b0, MAWLen} + 9'd1))
                        else uvm_report_error("SVA_AXI", "AXI W beats accepted before AW exceed AWLEN");
                    // Checks that WLAST agrees with the AWLEN beat count.
                    assert (wr_data_done ==
                            (wr_beats_seen == ({1'b0, MAWLen} + 9'd1)))
                        else uvm_report_error("SVA_AXI", "AXI WLAST accepted before AW does not match AWLEN");
                end
            end

            if (MWValid && MWReady)
            begin
                // Checks that no W beat is accepted after WLAST and before the prior B response.
                assert (!wr_data_done || (MBValid && MBReady))
                    else uvm_report_error("SVA_AXI", "AXI W beat accepted after WLAST and before the prior B response");
                // Checks that each W beat has at least one write strobe when required.
                assert (!REQUIRE_NONZERO_WSTRB || (MWStrb != '0))
                    else uvm_report_error("SVA_AXI", "AXI W beat accepted with all write strobes low");
                if ((MAWValid && MAWReady) || (wr_addr_seen && !(MBValid && MBReady)))
                begin
                    // Checks that a W burst does not exceed the AWLEN beat count.
                    assert (((MBValid && MBReady) ? 9'd0 : wr_beats_seen) <
                            ((MAWValid && MAWReady) ? ({1'b0, MAWLen} + 9'd1) : wr_beats_expected))
                        else uvm_report_error("SVA_AXI", "AXI W burst contains more beats than AWLEN");
                    // Checks that WLAST is set exactly on the last beat of the write burst.
                    assert (MWLast ==
                            ((((MBValid && MBReady) ? 9'd0 : wr_beats_seen) + 9'd1) ==
                             ((MAWValid && MAWReady) ? ({1'b0, MAWLen} + 9'd1) : wr_beats_expected)))
                        else uvm_report_error("SVA_AXI", "AXI WLAST does not match AWLEN beat count");
                end
                wr_beats_seen <= ((MBValid && MBReady) ? 9'd0 : wr_beats_seen) + 9'd1;
                wr_data_done  <= MWLast;
            end

            if (MRRValid && MRReady)
            begin
                // Checks that an R beat is accepted only for an outstanding read.
                assert (rd_data_active)
                    else uvm_report_error("SVA_AXI", "AXI R beat accepted without an outstanding AR transaction");
                // Checks that RLAST is set exactly on the last beat of the read burst.
                assert (MRRLast == (rd_beats_seen == (rd_beats_expected - 9'd1)))
                    else uvm_report_error("SVA_AXI", "AXI RLAST does not match ARLEN beat count");

                if (rd_data_active)
                begin
                    if (MRRLast)
                    begin
                        rd_beats_expected <= '0;
                        rd_beats_seen     <= '0;
                        rd_data_active    <= 1'b0;
                    end
                    else
                        rd_beats_seen <= rd_beats_seen + 9'd1;
                end
            end

            if (MARValid && MARReady)
            begin
                // Checks that no new AR handshake happens while a read burst is outstanding.
                assert (!rd_data_active || (MRRValid && MRReady && MRRLast))
                    else uvm_report_error("SVA_AXI", "AXI AR handshake occurred while a read transaction is still outstanding");
                rd_beats_expected <= {1'b0, MARLen} + 9'd1;
                rd_beats_seen     <= '0;
                rd_data_active    <= 1'b1;
            end
        end
    end

endmodule
