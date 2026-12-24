import shared_pkg::*;

// Used by boot_soc.sh as the Verilator top module.
module soc_vtop
#(
    parameter int PCLK_DIV = SOC_PCLK_DIV
)
(
    input  logic        clk,
    input  logic [7:0]  RxData,
    input  logic        RxSeq,
    output logic [7:0]  TxData,
    output logic [7:0]  TxSeq,
    output logic        SimFinish,
    output logic        SimPass,
    output logic [15:0] SimCode,
    output logic [63:0] Minstret,
    output logic [63:0] Pc
);

    localparam int BYTES      = FINAL_DATA_WIDTH / 8;
    localparam int BYTE_OFF_W = $clog2(BYTES);
    localparam int INDEX_W    = SOC_DRAM_LOG2 - BYTE_OFF_W;
    localparam int DEPTH      = 2**INDEX_W;

    logic [3:0] RstCnt;
    logic       Rst;

    // Clears the reset counter at time zero.
    initial
    begin
        RstCnt = '0;
    end

    // Counts clock cycles until the reset counter reaches eight.
    always_ff @(posedge clk)
    begin
        if (RstCnt != 4'd8)
            RstCnt <= RstCnt + 4'd1;
    end

    // Releases the reset when the counter reaches eight.
    always_comb
    begin
        Rst = (RstCnt == 4'd8);
    end

    logic [SOC_ADDR_WIDTH-1:0]        DramAWAddr;
    logic [7:0]                       DramAWLen;
    logic [CACHE_AXI_SIZE-1:0]        DramAWSize;
    axi_burst_t                       DramAWBurst;
    logic [2:0]                       DramAWProt;
    logic                             DramAWValid;
    logic                             DramAWReady;
    logic [FINAL_DATA_WIDTH-1:0]      DramWData;
    logic [BYTES-1:0]                 DramWStrb;
    logic                             DramWLast;
    logic                             DramWValid;
    logic                             DramWReady;
    logic                             DramBReady;
    axi_resp_t                        DramBResp;
    logic                             DramBValid;
    logic [SOC_ADDR_WIDTH-1:0]        DramARAddr;
    logic [7:0]                       DramARLen;
    logic [CACHE_AXI_SIZE-1:0]        DramARSize;
    axi_burst_t                       DramARBurst;
    logic [2:0]                       DramARProt;
    logic                             DramARValid;
    logic                             DramARReady;
    logic                             DramRReady;
    logic [FINAL_DATA_WIDTH-1:0]      DramRData;
    axi_resp_t                        DramRResp;
    logic                             DramRLast;
    logic                             DramRValid;
    logic [7:0]                       UartTxByte;
    logic                             UartTxValid;
    logic [7:0]                       UartRxByte;
    logic                             UartRxValid;

    bit [1:0] RtcPhase = '0;

    // Generate the registered 2.5 MHz timebase from the nominal 10 MHz clock.
    always @(posedge clk)
    begin
        RtcPhase <= RtcPhase + 2'd1;
    end

    riscv_soc #(
        .DATA_WIDTH(FINAL_DATA_WIDTH),
        .ADDR_WIDTH(SOC_ADDR_WIDTH),
        .AXI_SIZE(CACHE_AXI_SIZE),
        .PCLK_DIV(PCLK_DIV)
    )
    DUT
    (
        .clk(clk),
        .rtc_i(RtcPhase[1]),
        .rst(Rst),
        .DramAWAddr(DramAWAddr),
        .DramAWLen(DramAWLen),
        .DramAWSize(DramAWSize),
        .DramAWBurst(DramAWBurst),
        .DramAWProt(DramAWProt),
        .DramAWValid(DramAWValid),
        .DramAWReady(DramAWReady),
        .DramWData(DramWData),
        .DramWStrb(DramWStrb),
        .DramWLast(DramWLast),
        .DramWValid(DramWValid),
        .DramWReady(DramWReady),
        .DramBReady(DramBReady),
        .DramBResp(DramBResp),
        .DramBValid(DramBValid),
        .DramARAddr(DramARAddr),
        .DramARLen(DramARLen),
        .DramARSize(DramARSize),
        .DramARBurst(DramARBurst),
        .DramARProt(DramARProt),
        .DramARValid(DramARValid),
        .DramARReady(DramARReady),
        .DramRReady(DramRReady),
        .DramRData(DramRData),
        .DramRResp(DramRResp),
        .DramRLast(DramRLast),
        .DramRValid(DramRValid),
        .UartTxByte(UartTxByte),
        .UartTxValid(UartTxValid),
        .UartRxByte(UartRxByte),
        .UartRxValid(UartRxValid),
        .SimFinish(SimFinish),
        .SimPass(SimPass),
        .SimCode(SimCode)
    );

    // Exposes the retired instruction count and the M-stage PC of the core.
    always_comb
    begin
        Minstret = DUT.Core.Execute.CSR.Minstret;
        Pc       = 64'(DUT.Core.Execute.PCM);
    end

    logic RxSeqSeen;

    // Clears the UART capture and injection state at time zero.
    initial
    begin
        TxData      = '0;
        TxSeq       = '0;
        RxSeqSeen   = 1'b0;
        UartRxByte  = '0;
        UartRxValid = 1'b0;
    end

    // Captures the UART TX byte after reset and injects the UART RX byte on a sequence change.
    always_ff @(posedge DUT.PClk)
    begin
        if (Rst && UartTxValid)
        begin
            TxData <= UartTxByte;
            TxSeq  <= TxSeq + 8'd1;
        end
        UartRxValid <= 1'b0;
        if (RxSeq != RxSeqSeen)
        begin
            RxSeqSeen   <= RxSeq;
            UartRxByte  <= RxData;
            UartRxValid <= 1'b1;
        end
    end

    logic [FINAL_DATA_WIDTH-1:0] Mem [DEPTH];
    logic [SOC_DRAM_LOG2-1:0]    RAddr;
    logic [SOC_DRAM_LOG2-1:0]    RNext;
    logic [SOC_DRAM_LOG2-1:0]    WAddr;
    logic [CACHE_AXI_SIZE-1:0]   RSize;
    logic [CACHE_AXI_SIZE-1:0]   WSize;
    axi_burst_t                  RBurst;
    axi_burst_t                  WBurst;
    logic [7:0]                  RLen;
    logic [7:0]                  RCnt;
    logic                        RActive;
    logic                        WActive;
    logic [INDEX_W-1:0]          ArIndex;
    logic [INDEX_W-1:0]          RNextIndex;
    logic [INDEX_W-1:0]          WIndex;
    string                       ImageFile;

    // Zero-fills the DRAM array and loads the IMAGE plusarg file into it.
    initial
    begin
        foreach (Mem[i])
            Mem[i] = '0;
        if ($value$plusargs("IMAGE=%s", ImageFile))
            $readmemh(ImageFile, Mem);
    end

    // Computes the next read address, the DRAM indices and the constant DRAM readies and responses.
    always_comb
    begin
        if (RBurst == FIXED)
            RNext = RAddr;
        else
            RNext = RAddr + (SOC_DRAM_LOG2'(1) << RSize);
        ArIndex     = DramARAddr[SOC_DRAM_LOG2-1:BYTE_OFF_W];
        RNextIndex  = RNext[SOC_DRAM_LOG2-1:BYTE_OFF_W];
        WIndex      = WAddr[SOC_DRAM_LOG2-1:BYTE_OFF_W];
        DramARReady = !RActive;
        DramAWReady = !WActive && !DramBValid;
        DramWReady  = WActive;
        DramBResp   = AXI_OKAY;
        DramRResp   = AXI_OKAY;
    end

    // Runs the AXI read and write channels of the DRAM model.
    always_ff @(posedge clk or negedge Rst)
    begin
        if (!Rst)
        begin
            RActive    <= 1'b0;
            WActive    <= 1'b0;
            DramRValid <= 1'b0;
            DramRData  <= '0;
            DramRLast  <= 1'b0;
            DramBValid <= 1'b0;
            RAddr      <= '0;
            WAddr      <= '0;
            RLen       <= '0;
            RCnt       <= '0;
            RSize      <= '0;
            WSize      <= '0;
            RBurst     <= FIXED;
            WBurst     <= FIXED;
        end
        else
        begin
            if (DramARValid && DramARReady)
            begin
                RActive    <= 1'b1;
                DramRValid <= 1'b1;
                DramRData  <= Mem[ArIndex];
                DramRLast  <= (DramARLen == 8'd0);
                RAddr      <= DramARAddr[SOC_DRAM_LOG2-1:0];
                RLen       <= DramARLen;
                RSize      <= DramARSize;
                RBurst     <= DramARBurst;
                RCnt       <= 8'd0;
            end
            else if (DramRValid && DramRReady)
            begin
                if (DramRLast)
                begin
                    RActive    <= 1'b0;
                    DramRValid <= 1'b0;
                    DramRLast  <= 1'b0;
                end
                else
                begin
                    RCnt      <= RCnt + 8'd1;
                    RAddr     <= RNext;
                    DramRData <= Mem[RNextIndex];
                    DramRLast <= ((RCnt + 8'd1) == RLen);
                end
            end

            if (DramAWValid && DramAWReady)
            begin
                WActive <= 1'b1;
                WAddr   <= DramAWAddr[SOC_DRAM_LOG2-1:0];
                WSize   <= DramAWSize;
                WBurst  <= DramAWBurst;
            end
            else if (DramWValid && DramWReady)
            begin
                for (int b = 0; b < BYTES; b++)
                begin
                    if (DramWStrb[b])
                        Mem[WIndex][8*b +: 8] <= DramWData[8*b +: 8];
                end
                if (WBurst != FIXED)
                    WAddr <= WAddr + (SOC_DRAM_LOG2'(1) << WSize);
                if (DramWLast)
                begin
                    WActive    <= 1'b0;
                    DramBValid <= 1'b1;
                end
            end
            if (DramBValid && DramBReady)
                DramBValid <= 1'b0;
        end
    end

    logic unused_dram;

    // Ties the unused DRAM address, length and protection bits into a dummy signal.
    always_comb
    begin
        unused_dram = ^{DramAWAddr[SOC_ADDR_WIDTH-1:SOC_DRAM_LOG2], DramARAddr[SOC_ADDR_WIDTH-1:SOC_DRAM_LOG2], DramAWLen, DramAWProt, DramARProt};
    end

endmodule
