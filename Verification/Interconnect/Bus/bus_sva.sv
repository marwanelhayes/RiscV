import uvm_pkg::*;
import shared_pkg::*;

// Used by bus_top and soc_top via bind axi_apb_bridge as BusSva.
module bus_sva
#(
    parameter int NDEV  = 3,
    parameter int OFF_W = 26,
    parameter int DATA_WIDTH = 64
)
(
    input logic                  clk,
    input logic                  rst,
    input logic                  PClk,
    input logic                  PRst,
    input logic                  Req,
    input logic                  Ack,
    input logic [NDEV-1:0]       PSel,
    input logic                  PEnable,
    input logic                  PWrite,
    input logic [OFF_W-1:0]      PAddr,
    input logic [31:0]           PWData,
    input logic [3:0]            PStrb,
    input logic [NDEV-1:0]       PReady,
    input logic [NDEV-1:0]       PSlvErr,
    input logic [7:0]            MARLen,
    input logic [7:0]            MAWLen,
    input logic                  MWValid,
    input logic                  MARValid,
    input logic                  MARReady,
    input logic                  MRReady,
    input logic                  MRRValid,
    input logic                  MRRLast,
    input logic                  MAWValid,
    input logic                  MAWReady,
    input logic                  MBValid,
    input logic                  MBReady,
    input logic [DATA_WIDTH-1:0] MRRData,
    input axi_resp_t             MRRResp,
    input axi_resp_t             MBResp
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    for (genvar d = 0; d < NDEV; d++)
    begin : g_apb
        APB_Assertions #(.OFF_W(OFF_W)) ApbDev
            (.clk(PClk), .rst(PRst), .PSelAny(|PSel), .PSel(PSel[d]), .PEnable, .PWrite, .PAddr, .PWData, .PStrb,
             .PReady(PReady[d]), .PSlvErr(PSlvErr[d]));
    end

    // Checks that at most one APB device is selected.
    a_onehot_sel: assert property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) $onehot0(PSel))
        else uvm_report_error("SVA_BUS", "more than one APB device selected");
    // Covers the a_onehot_sel property.
    a_onehot_sel_cover: cover property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) $onehot0(PSel));

    // Checks that an APB setup phase starts only from idle or right after a completed access.
    a_one_inflight: assert property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1)
                                     (|PSel) && !PEnable |-> !$past(|PSel) || ($past(PEnable) && $past(|(PSel & PReady))))
        else uvm_report_error("SVA_BUS", "APB setup phase while another transfer is in flight");
    // Covers the a_one_inflight property.
    a_one_inflight_cover: cover property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1)
                                          (|PSel) && !PEnable |-> !$past(|PSel) || ($past(PEnable) && $past(|(PSel & PReady))));

    // Checks that an APB transfer only occurs with a pending request.
    a_sel_needs_req: assert property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) (|PSel) |-> Req)
        else uvm_report_error("SVA_BUS", "APB transfer without a pending request");
    // Covers the a_sel_needs_req property.
    a_sel_needs_req_cover: cover property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) (|PSel) |-> Req);

    // Checks that no APB transfer is selected while Ack is high.
    a_no_sel_in_ack: assert property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) Ack |-> !(|PSel))
        else uvm_report_error("SVA_BUS", "APB transfer while Ack is high");
    // Covers the a_no_sel_in_ack property.
    a_no_sel_in_ack_cover: cover property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) Ack |-> !(|PSel));

    // Checks that a burst read starts no APB transfer until its last R beat.
    a_burst_no_apb: assert property (MARValid && MARReady && MARLen != 8'd0 |=>
                                     !(|PSel) until_with (MRRValid && MRReady && MRRLast))
        else uvm_report_error("SVA_BUS", "APB transfer started for a burst read");
    // Covers the a_burst_no_apb property.
    a_burst_no_apb_cover: cover property (MARValid && MARReady && MARLen != 8'd0 |=>
                                     !(|PSel) until_with (MRRValid && MRReady && MRRLast));

    // Checks that Req only rises while Ack is low.
    a_req_after_ack_low: assert property ($rose(Req) |-> !Ack)
        else uvm_report_error("SVA_BUS", "Req rose while Ack was high");
    // Covers the a_req_after_ack_low property.
    a_req_after_ack_low_cover: cover property ($rose(Req) |-> !Ack);

    logic       PendRd;
    logic       PendWr;
    logic [7:0] ExpLen;
    logic [7:0] RBeats;
    logic       ArHs;
    logic       AwHs;
    logic       RHs;
    logic       BHs;

    // Derives the AR, AW, R and B handshake strobes.
    always_comb
    begin
        ArHs = MARValid && MARReady;
        AwHs = MAWValid && MAWReady;
        RHs  = MRRValid && MRReady;
        BHs  = MBValid && MBReady;
    end

    // Tracks the pending read and write, the expected read length and the received read beats.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            PendRd <= 1'b0;
            PendWr <= 1'b0;
            RBeats <= 8'd0;
        end
        else
        begin
            if (ArHs)
            begin
                PendRd <= 1'b1;
                ExpLen <= MARLen;
                RBeats <= 8'd0;
            end
            else if (RHs && MRRLast)
            begin
                PendRd <= 1'b0;
            end
            else if (RHs)
            begin
                RBeats <= RBeats + 8'd1;
            end
            if (AwHs)
                PendWr <= 1'b1;
            else if (BHs)
                PendWr <= 1'b0;
        end
    end

    // Checks that no AR or AW is accepted while another beat is in flight.
    a_one_beat: assert property (!((ArHs || AwHs) && (PendRd || PendWr)))
        else uvm_report_error("SVA_BUS", "AXI beat accepted while another beat is in flight");
    // Covers the a_one_beat property.
    a_one_beat_cover: cover property (!((ArHs || AwHs) && (PendRd || PendWr)));

    // Checks that every R beat belongs to a pending read.
    a_r_pending: assert property (RHs |-> PendRd)
        else uvm_report_error("SVA_BUS", "R beat without a pending read");
    // Covers the a_r_pending property.
    a_r_pending_cover: cover property (RHs |-> PendRd);

    // Checks that every B response belongs to a pending write.
    a_b_pending: assert property (BHs |-> PendWr)
        else uvm_report_error("SVA_BUS", "B response without a pending write");
    // Covers the a_b_pending property.
    a_b_pending_cover: cover property (BHs |-> PendWr);

    // Checks that RLAST marks the beat count of ARLEN + 1.
    a_r_beat_count: assert property (RHs |-> (MRRLast == (RBeats == ExpLen)))
        else uvm_report_error("SVA_BUS", "R beat count differs from ARLEN + 1");
    // Covers AR and AW + W presented in the same cycle.
    c_ar_aw_w_same_cycle: cover property (MARValid && MAWValid && MWValid);
    // Covers AR and AW + W presented together while idle, then both accepted.
    c_ar_aw_w_then_both: cover property (MARValid && MAWValid && MWValid && !PendRd && !PendWr ##[0:$] ArHs ##[1:$] AwHs);
    // Covers AR and a burst AW + W presented in the same cycle.
    c_ar_aw_w_burst_write: cover property (MARValid && MAWValid && MWValid && MAWLen != 8'd0);

    // Covers the a_r_beat_count property.
    a_r_beat_count_cover: cover property (RHs |-> (MRRLast == (RBeats == ExpLen)));

    logic ReqUsed;
    logic AckSeen;

    // Records whether the accepted beat raised an APB request and whether the APB side acknowledged it.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ReqUsed <= 1'b0;
            AckSeen <= 1'b0;
        end
        else if (ArHs || AwHs)
        begin
            ReqUsed <= 1'b0;
            AckSeen <= 1'b0;
        end
        else
        begin
            if (Req)
                ReqUsed <= 1'b1;
            if (Ack)
                AckSeen <= 1'b1;
        end
    end

    // Checks that an R or B response to a beat sent to the APB side appears only after the APB side acknowledged it.
    a_resp_after_ack: assert property ((MRRValid || MBValid) |-> (!ReqUsed || AckSeen))
        else uvm_report_error("SVA_BUS", "AXI response before the APB transfer completed");
    // Covers the a_resp_after_ack property.
    a_resp_after_ack_cover: cover property ((MRRValid || MBValid) |-> (!ReqUsed || AckSeen));
    // Covers an R or B response that follows a completed APB transfer.
    c_resp_after_apb: cover property ((MRRValid || MBValid) && ReqUsed && AckSeen);

    // Checks that the R data and response are zero and OKAY while RVALID is low.
    a_rdata_idle: assert property (!MRRValid |-> (MRRData == '0 && MRRResp == AXI_OKAY))
        else uvm_report_error("SVA_BUS", "R data or response driven while RVALID is low");
    // Covers the a_rdata_idle property.
    a_rdata_idle_cover: cover property (!MRRValid |-> (MRRData == '0 && MRRResp == AXI_OKAY));

    // Checks that the B response is OKAY while BVALID is low.
    a_bresp_idle: assert property (!MBValid |-> (MBResp == AXI_OKAY))
        else uvm_report_error("SVA_BUS", "B response driven while BVALID is low");
    // Covers the a_bresp_idle property.
    a_bresp_idle_cover: cover property (!MBValid |-> (MBResp == AXI_OKAY));

    // Checks that PAddr is zero whenever no APB device is selected.
    a_paddr_idle: assert property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) (PSel == '0) |-> (PAddr == '0))
        else uvm_report_error("SVA_BUS", "APB address driven while no device is selected");
    // Covers the a_paddr_idle property.
    a_paddr_idle_cover: cover property (@(posedge PClk) disable iff ($sampled(PRst) !== 1'b1) (PSel == '0) |-> (PAddr == '0));

endmodule

// Used by bus_top via bind axi_apb_bridge as SplitSva.
module bus_split_sva
#(
    parameter int NDEV  = 3,
    parameter int OFF_W = 26,
    parameter int DATA_WIDTH = 64
)
(
    input logic             PClk,
    input logic             PRst,
    input logic [NDEV-1:0]  PSel,
    input logic             PEnable,
    input logic             PWrite,
    input logic             PSplit,
    input logic [OFF_W-1:0] PAddr,
    input logic [NDEV-1:0]  PReady,
    input logic [NDEV-1:0]  PSlvErr
);

    default clocking @(posedge PClk);
    endclocking

    logic Done;
    logic PairOpen;

    // Derives the completion of an APB access.
    always_comb
    begin
        Done = PEnable && |(PSel & PReady);
    end

    // Tracks a completed low half whose high half is still due.
    always @(posedge PClk or negedge PRst)
    begin
        if (!PRst)
            PairOpen <= 1'b0;
        else if (Done)
            PairOpen <= PSplit && !PAddr[2];
    end

    // Checks that no APB select or enable is driven during reset.
    a_apb_reset_quiet: assert property (PRst === 1'b0 |-> !(|PSel) && !PEnable)
        else uvm_report_error("SVA_SPLIT", "APB bus driven during reset");
    // Covers the a_apb_reset_quiet property.
    a_apb_reset_quiet_cover: cover property (PRst === 1'b0 |-> !(|PSel) && !PEnable);

    // Checks that a selected access is split only on a 64-bit data bus.
    a_psplit_only_wide: assert property (disable iff ($sampled(PRst) !== 1'b1) (|PSel) && PSplit |-> DATA_WIDTH == 64)
        else uvm_report_error("SVA_SPLIT", "PSplit high on a 32-bit data bus");
    // Covers a selected cycle that meets the a_psplit_only_wide property.
    a_psplit_only_wide_cover: cover property (disable iff ($sampled(PRst) !== 1'b1)
                                              (|PSel) && (!PSplit || DATA_WIDTH == 64));

    // Checks that PSplit does not change before the access completes.
    a_psplit_stable: assert property (disable iff ($sampled(PRst) !== 1'b1) (|PSel) && !Done |=> $stable(PSplit))
        else uvm_report_error("SVA_SPLIT", "PSplit changed during a transfer");
    // Covers the a_psplit_stable property.
    a_psplit_stable_cover: cover property (disable iff ($sampled(PRst) !== 1'b1) (|PSel) && !Done |=> $stable(PSplit));

    if (DATA_WIDTH == 64)
    begin : g_wide
        // A split low half is followed, with PSplit held, by the high half of the same word, direction and device.
        property p_psplit_pair;
            logic [OFF_W-1:0] a;
            logic [NDEV-1:0]  s;
            logic             w;
            disable iff ($sampled(PRst) !== 1'b1)
            (Done && PSplit && !PAddr[2], a = PAddr, s = PSel, w = PWrite) |=>
                (PSplit && !(|PSel))[*0:$] ##1 (PSel == s && !PEnable && PSplit && PWrite == w && PAddr == (a | OFF_W'(4)));
        endproperty

        // Checks the p_psplit_pair property.
        a_psplit_pair: assert property (p_psplit_pair)
            else uvm_report_error("SVA_SPLIT", "split low half not followed by its high half under PSplit");
        // Covers the a_psplit_pair property.
        a_psplit_pair_cover: cover property (p_psplit_pair);

        // Checks that a split high half follows a split low half.
        a_psplit_high_after_low: assert property (disable iff ($sampled(PRst) !== 1'b1) (|PSel) && PSplit && PAddr[2] |-> PairOpen)
            else uvm_report_error("SVA_SPLIT", "split high half without a low half");
        // Covers the a_psplit_high_after_low property.
        a_psplit_high_after_low_cover: cover property (disable iff ($sampled(PRst) !== 1'b1) (|PSel) && PSplit && PAddr[2] |-> PairOpen);

        // Covers a split low half that answers PSLVERR.
        c_psplit_err_lo: cover property (disable iff ($sampled(PRst) !== 1'b1) Done && PSplit && !PAddr[2] && |(PSel & PSlvErr));
        // Covers a split high half that answers PSLVERR.
        c_psplit_err_hi: cover property (disable iff ($sampled(PRst) !== 1'b1) Done && PSplit && PAddr[2] && |(PSel & PSlvErr));
    end

endmodule
