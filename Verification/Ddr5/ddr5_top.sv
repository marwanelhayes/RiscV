// Used by the DDR5 controller simulation as the top module.
module ddr5_top
#(
    parameter int ID_WIDTH    = 4,
    parameter bit BENCH_MODEL = 0
);

    timeunit 1ns;
    timeprecision 1ps;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import axi_item_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_test_pkg::*;

    localparam int DATA_WIDTH = FINAL_DATA_WIDTH;

    bit clk;
    bit PClk;
    bit DfiClk;
    bit Ck;

    logic [1:0] BResp;
    logic [1:0] RResp;
    logic       PReady;
    logic       PSlvErr;
    logic [2:0] AWSize;
    logic [2:0] ARSize;

    logic [ID_WIDTH-1:0] BId;
    logic [ID_WIDTH-1:0] RId;

    int unsigned axi_mhz = 400;
    int unsigned apb_mhz = 100;

    bit      g_axi;
    bit      g_apb;
    realtime t_axi;
    realtime t_apb;

    logic [ID_WIDTH+1:0]                  b_word;
    logic [ID_WIDTH+DATA_WIDTH+2:0]       r_word;

    logic        ob_sel;
    logic        ob_en;
    logic [11:0] ob_addr;
    logic [31:0] ob_data;

    logic        s_en;
    logic        s_wr;
    logic [11:0] s_addr;
    logic [31:0] s_data;
    logic [3:0]  s_strb;

    clock_interface    clk_intf (DfiClk);
    axi_agent_interface axi_intf (clk, clk_intf.rst);
    apb_interface       apb_intf (PClk, clk_intf.rst);
    ddr5_phy_interface  phy_intf (.DfiClk(DfiClk), .rst(clk_intf.rst));

    ddr5_phy Phy
    (
        .intf(phy_intf),
        .Ck(Ck)
    );

    // Narrows the size fields of the agent to the port width.
    always_comb
    begin
        AWSize = 3'(axi_intf.MAWSize);
        ARSize = 3'(axi_intf.MARSize);
    end

    // Shows the traffic of another peripheral on the shared APB signals while PSel is low.
    always_comb
    begin
        s_en = apb_intf.PEnable;
        s_wr = apb_intf.PWrite;
        s_addr = apb_intf.PAddr[11:0];
        s_data = apb_intf.PWData;
        s_strb = apb_intf.PStrb;
        if (apb_intf.PSel !== 1'b1 && ob_sel === 1'b1)
        begin
            s_en = ob_en;
            s_wr = 1'b1;
            s_addr = ob_addr;
            s_data = ob_data;
            s_strb = 4'hF;
        end
    end

    // Steps the other peripheral through setup and access phases with random register offsets and data.
    always @(posedge PClk)
    begin
        if (phy_intf.ApbOther !== 1'b1 || clk_intf.rst !== 1'b1 || apb_intf.PSel !== 1'b0)
        begin
            ob_sel <= 1'b0;
            ob_en <= 1'b0;
        end
        else if (ob_sel !== 1'b1 || ob_en === 1'b1)
        begin
            ob_sel <= 1'b1;
            ob_en <= 1'b0;
            ob_addr <= 12'($urandom_range(0, 23) * 4);
            ob_data <= $urandom();
        end
        else
            ob_en <= 1'b1;
    end

    // Inverts the AXI inputs of the controller for a part of one clock period.
    always @(posedge clk)
    begin
        t_axi = $realtime;
        if (phy_intf.GlitchAxi === 1'b1 && clk_intf.rst === 1'b1)
        begin
            #0.300;
            g_axi = 1;
            #0.900;
            g_axi = 0;
        end
    end

    // Inverts the APB inputs of the controller for a part of one clock period.
    always @(posedge PClk)
    begin
        t_apb = $realtime;
        if (phy_intf.GlitchApb === 1'b1 && clk_intf.rst === 1'b1)
        begin
            #0.300;
            g_apb = 1;
            #0.900;
            g_apb = 0;
        end
    end

    // Holds each response payload of the controller while its VALID is high.
    always_comb
    begin
        b_word = '0;
        r_word = '0;
        if (axi_intf.MBValid === 1'b1)
            b_word = {BId, BResp};
        if (axi_intf.MRRValid === 1'b1)
            r_word = {RId, axi_intf.MRRData, RResp, axi_intf.MRRLast};
    end

    // Checks that no AXI output changes between two rising edges of the AXI clock while the inputs are inverted.
    always @(axi_intf.MAWReady, axi_intf.MWReady, axi_intf.MARReady, axi_intf.MBValid, axi_intf.MRRValid, b_word, r_word)
    begin
        if (phy_intf.GlitchAxi === 1'b1 && clk_intf.rst === 1'b1)
        begin
            // Checks that the AXI output changes at a clock edge.
            a_axi_still: assert ($realtime == t_axi)
                else uvm_report_error("SVA_GLITCH", "an AXI output changed between two clock edges");
            // Covers a change of an AXI output at a clock edge.
            a_axi_still_cover: cover ($realtime == t_axi);
        end
    end

    // Checks that no response payload changes between two rising edges of the AXI clock, also while its VALID is low.
    always @(axi_intf.MRRData, RId, RResp, axi_intf.MRRLast, BId, BResp)
    begin
        if (clk_intf.rst === 1'b1)
        begin
            // Checks that the response payload changes at a clock edge.
            a_axi_payload_still: assert ($realtime == t_axi)
                else uvm_report_error("SVA_GLITCH", "an AXI response payload changed between two clock edges");
            // Covers a change of a response payload at a clock edge.
            a_axi_payload_still_cover: cover ($realtime == t_axi);
        end
    end

    // Checks that no APB output changes between two rising edges of the APB clock while the inputs are inverted.
    always @(apb_intf.PRData, PReady, PSlvErr)
    begin
        if (phy_intf.GlitchApb === 1'b1 && clk_intf.rst === 1'b1)
        begin
            // Checks that the APB output changes at a clock edge.
            a_apb_still: assert ($realtime == t_apb)
                else uvm_report_error("SVA_GLITCH", "an APB output changed between two clock edges");
            // Covers a change of an APB output at a clock edge.
            a_apb_still_cover: cover ($realtime == t_apb);
        end
    end

    assign axi_intf.MBId = AXI_IDW'(BId);
    assign axi_intf.MRRId = AXI_IDW'(RId);
    assign axi_intf.MBResp = axi_resp_t'(BResp);
    assign axi_intf.MRRResp = axi_resp_t'(RResp);
    assign apb_intf.PReady = PReady;
    assign apb_intf.PSlvErr = PSlvErr;

    if (BENCH_MODEL)
    begin : Ctrl
        ddr5_ctrl_model #(.DATA_WIDTH(DATA_WIDTH), .ID_WIDTH(ID_WIDTH)) Dut
        (
            .clk(clk),
            .PClk(PClk),
            .DfiClk(DfiClk),
            .rst(clk_intf.rst),
            .AWId(axi_intf.MAWId[ID_WIDTH-1:0] ^ {ID_WIDTH{g_axi}}),
            .AWAddr(32'(axi_intf.MAWAddr) ^ {32{g_axi}}),
            .AWLen(axi_intf.MAWLen ^ {8{g_axi}}),
            .AWSize(AWSize ^ {3{g_axi}}),
            .AWBurst(axi_intf.MAWBurst ^ {2{g_axi}}),
            .AWValid((axi_intf.MAWValid && clk_intf.rst) ^ g_axi),
            .AWReady(axi_intf.MAWReady),
            .WData(axi_intf.MWData ^ {DATA_WIDTH{g_axi}}),
            .WStrb(axi_intf.MWStrb ^ {DATA_WIDTH/8{g_axi}}),
            .WLast(axi_intf.MWLast ^ g_axi),
            .WValid((axi_intf.MWValid && clk_intf.rst) ^ g_axi),
            .WReady(axi_intf.MWReady),
            .BId(BId),
            .BResp(BResp),
            .BValid(axi_intf.MBValid),
            .BReady(axi_intf.MBReady ^ g_axi),
            .ARId(axi_intf.MARId[ID_WIDTH-1:0] ^ {ID_WIDTH{g_axi}}),
            .ARAddr(32'(axi_intf.MARAddr) ^ {32{g_axi}}),
            .ARLen(axi_intf.MARLen ^ {8{g_axi}}),
            .ARSize(ARSize ^ {3{g_axi}}),
            .ARBurst(axi_intf.MARBurst ^ {2{g_axi}}),
            .ARValid((axi_intf.MARValid && clk_intf.rst) ^ g_axi),
            .ARReady(axi_intf.MARReady),
            .RId(RId),
            .RData(axi_intf.MRRData),
            .RResp(RResp),
            .RLast(axi_intf.MRRLast),
            .RValid(axi_intf.MRRValid),
            .RReady(axi_intf.MRReady ^ g_axi),
            .PSel(apb_intf.PSel ^ g_apb),
            .PEnable(s_en ^ g_apb),
            .PWrite(s_wr ^ g_apb),
            .PAddr(s_addr ^ {12{g_apb}}),
            .PWData(s_data ^ {32{g_apb}}),
            .PStrb(s_strb ^ {4{g_apb}}),
            .PRData(apb_intf.PRData),
            .PReady(PReady),
            .PSlvErr(PSlvErr),
            .DfiResetN(phy_intf.DfiResetN),
            .DfiCsN(phy_intf.DfiCsN),
            .DfiCa(phy_intf.DfiCa),
            .DfiWrEn(phy_intf.DfiWrEn),
            .DfiWrData(phy_intf.DfiWrData),
            .DfiWrMask(phy_intf.DfiWrMask),
            .DfiRdValid(phy_intf.DfiRdValid),
            .DfiRdData(phy_intf.DfiRdData),
            .TrainReq(phy_intf.TrainReq),
            .TrainStage(phy_intf.TrainStage),
            .TrainDone(phy_intf.TrainDone)
        );
    end
    else
    begin : Ctrl
        ddr5_ctrl #(.DATA_WIDTH(DATA_WIDTH), .ID_WIDTH(ID_WIDTH)) Dut
        (
            .clk(clk),
            .PClk(PClk),
            .DfiClk(DfiClk),
            .rst(clk_intf.rst),
            .AWId(axi_intf.MAWId[ID_WIDTH-1:0] ^ {ID_WIDTH{g_axi}}),
            .AWAddr(32'(axi_intf.MAWAddr) ^ {32{g_axi}}),
            .AWLen(axi_intf.MAWLen ^ {8{g_axi}}),
            .AWSize(AWSize ^ {3{g_axi}}),
            .AWBurst(axi_intf.MAWBurst ^ {2{g_axi}}),
            .AWValid((axi_intf.MAWValid && clk_intf.rst) ^ g_axi),
            .AWReady(axi_intf.MAWReady),
            .WData(axi_intf.MWData ^ {DATA_WIDTH{g_axi}}),
            .WStrb(axi_intf.MWStrb ^ {DATA_WIDTH/8{g_axi}}),
            .WLast(axi_intf.MWLast ^ g_axi),
            .WValid((axi_intf.MWValid && clk_intf.rst) ^ g_axi),
            .WReady(axi_intf.MWReady),
            .BId(BId),
            .BResp(BResp),
            .BValid(axi_intf.MBValid),
            .BReady(axi_intf.MBReady ^ g_axi),
            .ARId(axi_intf.MARId[ID_WIDTH-1:0] ^ {ID_WIDTH{g_axi}}),
            .ARAddr(32'(axi_intf.MARAddr) ^ {32{g_axi}}),
            .ARLen(axi_intf.MARLen ^ {8{g_axi}}),
            .ARSize(ARSize ^ {3{g_axi}}),
            .ARBurst(axi_intf.MARBurst ^ {2{g_axi}}),
            .ARValid((axi_intf.MARValid && clk_intf.rst) ^ g_axi),
            .ARReady(axi_intf.MARReady),
            .RId(RId),
            .RData(axi_intf.MRRData),
            .RResp(RResp),
            .RLast(axi_intf.MRRLast),
            .RValid(axi_intf.MRRValid),
            .RReady(axi_intf.MRReady ^ g_axi),
            .PSel(apb_intf.PSel ^ g_apb),
            .PEnable(s_en ^ g_apb),
            .PWrite(s_wr ^ g_apb),
            .PAddr(s_addr ^ {12{g_apb}}),
            .PWData(s_data ^ {32{g_apb}}),
            .PStrb(s_strb ^ {4{g_apb}}),
            .PRData(apb_intf.PRData),
            .PReady(PReady),
            .PSlvErr(PSlvErr),
            .DfiResetN(phy_intf.DfiResetN),
            .DfiCsN(phy_intf.DfiCsN),
            .DfiCa(phy_intf.DfiCa),
            .DfiWrEn(phy_intf.DfiWrEn),
            .DfiWrData(phy_intf.DfiWrData),
            .DfiWrMask(phy_intf.DfiWrMask),
            .DfiRdValid(phy_intf.DfiRdValid),
            .DfiRdData(phy_intf.DfiRdData),
            .TrainReq(phy_intf.TrainReq),
            .TrainStage(phy_intf.TrainStage),
            .TrainDone(phy_intf.TrainDone)
        );
    end

    ddr5_axi_sva #(.DATA_WIDTH(DATA_WIDTH), .ID_WIDTH(ID_WIDTH)) AxiSva
    (
        .clk(clk),
        .rst(clk_intf.rst),
        .AWId(axi_intf.MAWId[ID_WIDTH-1:0]),
        .AWAddr(32'(axi_intf.MAWAddr)),
        .AWLen(axi_intf.MAWLen),
        .AWSize(AWSize),
        .AWBurst(axi_intf.MAWBurst),
        .AWValid(axi_intf.MAWValid && clk_intf.rst),
        .AWReady(axi_intf.MAWReady),
        .WData(axi_intf.MWData),
        .WStrb(axi_intf.MWStrb),
        .WLast(axi_intf.MWLast),
        .WValid(axi_intf.MWValid && clk_intf.rst),
        .WReady(axi_intf.MWReady),
        .BId(BId),
        .BResp(BResp),
        .BValid(axi_intf.MBValid),
        .BReady(axi_intf.MBReady),
        .ARId(axi_intf.MARId[ID_WIDTH-1:0]),
        .ARAddr(32'(axi_intf.MARAddr)),
        .ARLen(axi_intf.MARLen),
        .ARSize(ARSize),
        .ARBurst(axi_intf.MARBurst),
        .ARValid(axi_intf.MARValid && clk_intf.rst),
        .ARReady(axi_intf.MARReady),
        .RId(RId),
        .RData(axi_intf.MRRData),
        .RResp(RResp),
        .RLast(axi_intf.MRRLast),
        .RValid(axi_intf.MRRValid),
        .RReady(axi_intf.MRReady)
    );

    ddr5_dfi_sva DfiSva
    (
        .intf(phy_intf)
    );

    ddr5_fifo_sva #(.WIDTH(315)) ReqSva
    (
        .WrClk(Ctrl.Dut.ReqFifo.WrClk),
        .WrRst(Ctrl.Dut.ReqFifo.WrRst),
        .WrEn(Ctrl.Dut.ReqFifo.WrEn),
        .WrData(Ctrl.Dut.ReqFifo.WrData),
        .Full(Ctrl.Dut.ReqFifo.Full),
        .RdClk(Ctrl.Dut.ReqFifo.RdClk),
        .RdRst(Ctrl.Dut.ReqFifo.RdRst),
        .RdEn(Ctrl.Dut.ReqFifo.RdEn),
        .RdData(Ctrl.Dut.ReqFifo.RdData),
        .Empty(Ctrl.Dut.ReqFifo.Empty)
    );

    ddr5_fifo_sva #(.WIDTH(256)) RspSva
    (
        .WrClk(Ctrl.Dut.RspFifo.WrClk),
        .WrRst(Ctrl.Dut.RspFifo.WrRst),
        .WrEn(Ctrl.Dut.RspFifo.WrEn),
        .WrData(Ctrl.Dut.RspFifo.WrData),
        .Full(Ctrl.Dut.RspFifo.Full),
        .RdClk(Ctrl.Dut.RspFifo.RdClk),
        .RdRst(Ctrl.Dut.RspFifo.RdRst),
        .RdEn(Ctrl.Dut.RspFifo.RdEn),
        .RdData(Ctrl.Dut.RspFifo.RdData),
        .Empty(Ctrl.Dut.RspFifo.Empty)
    );

    ddr5_credit_sva CreditSva
    (
        .DfiClk(DfiClk),
        .rst(clk_intf.rst),
        .ReqRdEn(Ctrl.Dut.ReqFifo.RdEn),
        .ReqEmpty(Ctrl.Dut.ReqFifo.Empty),
        .ReqWrite(Ctrl.Dut.ReqFifo.RdData[314]),
        .clk(clk),
        .RspRdEn(Ctrl.Dut.RspFifo.RdEn),
        .RspEmpty(Ctrl.Dut.RspFifo.Empty)
    );

    APB_Assertions #(.OFF_W(12)) ApbSva
    (
        .clk(PClk),
        .rst(clk_intf.rst),
        .PSel(apb_intf.PSel),
        .PSelAny(apb_intf.PSel || ob_sel === 1'b1),
        .PEnable(s_en),
        .PWrite(s_wr),
        .PAddr(s_addr),
        .PWData(s_data),
        .PStrb(s_strb),
        .PReady(PReady),
        .PSlvErr(PSlvErr)
    );

    clocking req_cb @(posedge clk);
        default input #1step;
        input ReqWrEn = Ctrl.Dut.ReqFifo.WrEn;
        input ReqFull = Ctrl.Dut.ReqFifo.Full;
        input ReqWord = Ctrl.Dut.ReqFifo.WrData;
    endclocking:req_cb

    // Forgets the recorded requests and read credits at reset.
    always @(negedge clk_intf.rst)
    begin
        ddr5_pushed.delete();
        ddr5_push_log.delete();
        ddr5_write_times.delete();
        ddr5_credits = 0;
    end

    // Counts the controller clock periods between the sampling edges.
    always @(negedge DfiClk)
    begin
        ddr5_dfi_cycle++;
    end

    // Takes a read credit for each read request that leaves the queue.
    always @(posedge DfiClk)
    begin
        ddr5_req_empty = (Ctrl.Dut.ReqFifo.Empty === 1'b1);
        if (clk_intf.rst === 1'b1 && Ctrl.Dut.ReqFifo.RdEn === 1'b1 && Ctrl.Dut.ReqFifo.Empty === 1'b0 && Ctrl.Dut.ReqFifo.RdData[314] === 1'b0)
            ddr5_credits++;
    end

    // Returns a read credit for each response that leaves the response queue.
    always @(posedge clk)
    begin
        if (clk_intf.rst === 1'b1 && Ctrl.Dut.RspFifo.RdEn === 1'b1 && Ctrl.Dut.RspFifo.Empty === 1'b0 && ddr5_credits != 0)
            ddr5_credits--;
    end

    // Gives the classes a time base that runs while the clocks are stopped.
    initial
    begin
        forever
        begin
            #1;
            -> ddr5_free_tick;
        end
    end

    // Records every request that enters the request queue, in order, with the time of each write request.
    always @(req_cb)
    begin
        ddr5_req_full = (req_cb.ReqFull === 1'b1);
        if (clk_intf.rst === 1'b1 && req_cb.ReqWrEn === 1'b1 && req_cb.ReqFull === 1'b0)
        begin
            ddr5_push_t p;
            p.write = req_cb.ReqWord[314];
            p.block = req_cb.ReqWord[313:288];
            ddr5_pushed.push_back(p);
            ddr5_push_log.push_back(p.write);
            if (p.write)
                ddr5_write_times.push_back(ddr5_ps());
        end
    end

    // Makes the AXI clock at the rate of the run.
    initial
    begin
        realtime half;
        string clocks;
        int unsigned mhz [3];
        int n;
        if ($value$plusargs("CLOCKS=%s", clocks))
        begin
            n = 0;
            mhz = '{0, 0, 0};
            foreach (clocks[i])
            begin
                if (clocks[i] == "_")
                    n++;
                else if (n < 3)
                    mhz[n] = mhz[n] * 10 + int'(clocks[i] - "0");
            end
            if (n != 2 || !(mhz[0] inside {100, 400, 533}) || mhz[1] != 400 || !(mhz[2] inside {50, 100, 133}))
                `uvm_fatal("CLOCKS", {"bad +CLOCKS ", clocks})
            axi_mhz = mhz[0];
            apb_mhz = mhz[2];
        end
        // Selects the half period of the AXI clock.
        case (axi_mhz)
            100:     half = 5.000;
            400:     half = 1.250;
            533:     half = 0.938;
            default: half = 1.250;
        endcase
        ddr5_axi_mhz = axi_mhz;
        ddr5_apb_mhz = apb_mhz;
        clk = 0;
        #0.700;
        forever
        begin
            wait (phy_intf.StopClocks !== 1'b1);
            clk = !clk;
            #(half);
        end
    end

    // Makes the APB clock at the rate of the run.
    initial
    begin
        realtime half;
        #0.001;
        // Selects the half period of the APB clock.
        case (apb_mhz)
            50:      half = 10.000;
            133:     half = 3.750;
            default: half = 5.000;
        endcase
        PClk = 0;
        #1.100;
        forever
        begin
            wait (phy_intf.StopClocks !== 1'b1);
            PClk = !PClk;
            #(half);
        end
    end

    // Makes the device clock and the controller clock, one quarter of it, with coinciding rising edges.
    initial
    begin
        DfiClk = 0;
        Ck = 0;
        #1.250;
        forever
        begin
            for (int p = 0; p < 4; p++)
            begin
                wait (phy_intf.StopClocks !== 1'b1);
                if (p == 0)
                    DfiClk = 1;
                if (p == 2)
                    DfiClk = 0;
                Ck = 1;
                #0.312;
                wait (phy_intf.StopClocks !== 1'b1);
                Ck = 0;
                #0.313;
            end
        end
    end

    // Ends a hung run with one error after the simulated time limit of the test.
    initial
    begin
        string test;
        realtime limit;
        limit = 3ms;
        if ($value$plusargs("DDR5_TEST=%s", test) && test == "ddr_init_real_times_vseq")
            limit = 13ms;
        #(limit);
        `uvm_error("WATCHDOG", "simulated time limit reached")
        uvm_root::get().die();
    end

    // Gives the interfaces to the test and runs it.
    initial
    begin
        axi_intf.multi = 1;
        ddr5_id_width = ID_WIDTH;
        uvm_config_db #(virtual clock_interface)::set(null, "", "CLK_INTF", clk_intf);
        uvm_config_db #(virtual apb_interface)::set(null, "", "APB_INTF", apb_intf);
        uvm_config_db #(virtual axi_agent_interface)::set(null, "", "AXI_INTF", axi_intf);
        uvm_config_db #(virtual ddr5_phy_interface)::set(null, "", "PHY_INTF", phy_intf);
        run_test("ddr5_test");
    end

endmodule
