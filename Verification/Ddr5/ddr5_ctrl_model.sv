`include "uvm_macros.svh"

// Instantiated in ddr5_ctrl_model as ReqFifo and RspFifo.
module ddr5_fifo_model
#(
    parameter int WIDTH = 256,
    parameter int DEPTH = 4
)
(
    input  logic             WrClk,
    input  logic             WrRst,
    input  logic             WrEn,
    input  logic [WIDTH-1:0] WrData,
    output logic             Full,
    input  logic             RdClk,
    input  logic             RdRst,
    input  logic             RdEn,
    output logic [WIDTH-1:0] RdData,
    output logic             Empty
);

    timeunit 1ns;
    timeprecision 1ps;

    logic [WIDTH-1:0] Mem [DEPTH];
    int unsigned      WrPtr;
    int unsigned      RdPtr;
    int unsigned      WrPtrMeta;
    int unsigned      WrPtrSync;
    int unsigned      RdPtrMeta;
    int unsigned      RdPtrSync;

    // Starts the flags in their empty state.
    initial
    begin
        Full  = 1'b0;
        Empty = 1'b1;
    end

    // Stores accepted words and computes Full on the write clock.
    always @(posedge WrClk or negedge WrRst)
    begin
        if (!WrRst)
        begin
            WrPtr     <= 0;
            RdPtrMeta <= 0;
            RdPtrSync <= 0;
            Full      <= 1'b0;
        end
        else
        begin
            int unsigned Next;
            Next = WrPtr;
            if (WrEn && !Full)
            begin
                Mem[WrPtr % DEPTH] <= WrData;
                Next               = WrPtr + 1;
            end
            WrPtr     <= Next;
            RdPtrMeta <= RdPtr;
            RdPtrSync <= RdPtrMeta;
            Full      <= (Next - RdPtrSync) >= DEPTH;
        end
    end

    // Takes accepted words and shows the head word on the read clock.
    always @(posedge RdClk or negedge RdRst)
    begin
        if (!RdRst)
        begin
            RdPtr     <= 0;
            WrPtrMeta <= 0;
            WrPtrSync <= 0;
            Empty     <= 1'b1;
            RdData    <= '0;
        end
        else
        begin
            int unsigned Next;
            Next = RdPtr;
            if (RdEn && !Empty)
            begin
                Next = RdPtr + 1;
            end
            RdPtr     <= Next;
            WrPtrMeta <= WrPtr;
            WrPtrSync <= WrPtrMeta;
            Empty     <= WrPtrSync == Next;
            RdData    <= Mem[Next % DEPTH];
        end
    end

endmodule

// Instantiated in ddr5_top as the controller under test when the bench model is selected.
module ddr5_ctrl_model
#(
    parameter int DATA_WIDTH = 64,
    parameter int ID_WIDTH   = 4
)
(
    input  logic                    clk,
    input  logic                    PClk,
    input  logic                    DfiClk,
    input  logic                    rst,

    input  logic [ID_WIDTH-1:0]     AWId,
    input  logic [31:0]             AWAddr,
    input  logic [7:0]              AWLen,
    input  logic [2:0]              AWSize,
    input  logic [1:0]              AWBurst,
    input  logic                    AWValid,
    output logic                    AWReady,
    input  logic [DATA_WIDTH-1:0]   WData,
    input  logic [DATA_WIDTH/8-1:0] WStrb,
    input  logic                    WLast,
    input  logic                    WValid,
    output logic                    WReady,
    output logic [ID_WIDTH-1:0]     BId,
    output logic [1:0]              BResp,
    output logic                    BValid,
    input  logic                    BReady,
    input  logic [ID_WIDTH-1:0]     ARId,
    input  logic [31:0]             ARAddr,
    input  logic [7:0]              ARLen,
    input  logic [2:0]              ARSize,
    input  logic [1:0]              ARBurst,
    input  logic                    ARValid,
    output logic                    ARReady,
    output logic [ID_WIDTH-1:0]     RId,
    output logic [DATA_WIDTH-1:0]   RData,
    output logic [1:0]              RResp,
    output logic                    RLast,
    output logic                    RValid,
    input  logic                    RReady,

    input  logic                    PSel,
    input  logic                    PEnable,
    input  logic                    PWrite,
    input  logic [11:0]             PAddr,
    input  logic [31:0]             PWData,
    input  logic [3:0]              PStrb,
    output logic [31:0]             PRData,
    output logic                    PReady,
    output logic                    PSlvErr,

    output logic                    DfiResetN,
    output logic [3:0]              DfiCsN,
    output logic [3:0][13:0]        DfiCa,
    output logic                    DfiWrEn,
    output logic [127:0]            DfiWrData,
    output logic [15:0]             DfiWrMask,
    input  logic                    DfiRdValid,
    input  logic [127:0]            DfiRdData,
    output logic                    TrainReq,
    output logic                    TrainStage,
    input  logic                    TrainDone
);

    timeunit 1ns;
    timeprecision 1ps;

    import uvm_pkg::*;

    localparam int LANES = DATA_WIDTH / 8;

    string Fault = fault_arg();
    bit    FaultSeen;

    logic         ReqWrEn;
    logic [314:0] ReqWrData;
    logic         ReqFull;
    logic         ReqRdEn;
    logic [314:0] ReqRdData;
    logic         ReqEmpty;
    logic         RspWrEn;
    logic [255:0] RspWrData;
    logic         RspFull;
    logic         RspRdEn;
    logic [255:0] RspRdData;
    logic         RspEmpty;

    ddr5_fifo_model #(.WIDTH(315)) ReqFifo
    (
        .WrClk  (clk),
        .WrRst  (rst),
        .WrEn   (ReqWrEn),
        .WrData (ReqWrData),
        .Full   (ReqFull),
        .RdClk  (DfiClk),
        .RdRst  (rst),
        .RdEn   (ReqRdEn),
        .RdData (ReqRdData),
        .Empty  (ReqEmpty)
    );

    ddr5_fifo_model #(.WIDTH(256)) RspFifo
    (
        .WrClk  (DfiClk),
        .WrRst  (rst),
        .WrEn   (RspWrEn),
        .WrData (RspWrData),
        .Full   (RspFull),
        .RdClk  (clk),
        .RdRst  (rst),
        .RdEn   (RspRdEn),
        .RdData (RspRdData),
        .Empty  (RspEmpty)
    );

    // Reads the name of the planted fault from the command line.
    function automatic string fault_arg();
        string Name;
        if (!$value$plusargs("DDR5_FAULT=%s", Name))
        begin
            Name = "";
        end
        return Name;
    endfunction

    // Tells whether the named fault is selected.
    function automatic bit is_fault(string Name);
        return Fault == Name;
    endfunction

    // Reports once that the selected fault has changed the behaviour.
    function automatic void hit();
        if (!FaultSeen && (Fault != ""))
        begin
            FaultSeen = 1'b1;
            $display("FAULT %s ACTIVE", Fault);
        end
    endfunction

    // Returns the larger of two cycle numbers.
    function automatic int later(int A, int B);
        if (A > B)
        begin
            return A;
        end
        return B;
    endfunction

    // Rejects a fault name that the model does not know.
    initial
    begin
        if (!(Fault inside {"",
            "axi_awaddr_bit", "axi_bvalid_in_reset", "axi_bvalid_drops", "axi_rdata_changes_in_stall",
            "axi_bvalid_waits_for_bready", "axi_wready_before_address", "axi_arready_low_when_idle",
            "axi_bvalid_before_wlast", "axi_len_top_bits_ignored", "axi_rlast_one_early",
            "axi_fixed_unaligned_all_lanes", "axi_fixed_address_moves", "axi_wrap_does_not_return",
            "axi_carry_stops_at_4k", "axi_strobe_ignored", "axi_unaligned_start_masked", "axi_narrow_lane_shift",
            "axi_size_one_wrong", "axi_bid_wrong", "axi_rid_top_bit", "axi_okay_before_ready",
            "axi_refused_data_not_zero", "axi_burst_11_accepted", "axi_oversize_accepted",
            "axi_ready_sampled_per_beat", "axi_old_data_after_bvalid", "axi_slverr_when_full",
            "apb_write_in_setup", "apb_pready_low", "apb_reset_keeps_value", "apb_reset_value_trda",
            "apb_unused_bit_stored", "apb_strobe_ignored", "apb_unmapped_no_error", "apb_unaligned_accepted",
            "apb_status_write_no_error", "apb_lock_missing", "apb_refresh_locked",
            "init_real_tinit1_short", "init_real_tinit3_short", "init_mpc_order", "init_mr0_wrong",
            "init_mr4_wrong", "init_mr5_wrong", "init_mr6_wrong", "init_mr8_wrong", "init_mr13_code",
            "init_mpc_one_clock_cs", "init_ca_low_before_txpr", "init_txpr_short", "init_tmrd_short",
            "init_zqcal_short", "init_stage2_before_tdllk", "init_no_first_refresh", "init_state_code",
            "init_ready_early", "init_mrw_before_stage1", "train_command_during_request",
            "train_request_ignores_done_low", "train_ready_without_done", "ddr_row_bit_swap", "ddr_bit31_used",
            "ddr_bank_group_swap", "ddr_ca13_high", "ddr_ca_half_not_held", "ddr_column_bit_stuck",
            "ddr_no_auto_precharge", "ddr_trcd_short", "ddr_trc_short", "ddr_trda_short", "ddr_twra_short",
            "ddr_twtrl_short", "ddr_twtrs_short", "ddr_trfc_register_ignored", "ddr_twra_register_ignored",
            "ddr_write_word_swap", "ddr_write_data_one_clock_late", "ddr_mask_inverted", "ddr_wrp_always_high",
            "ddr_empty_block_sent", "ddr_two_transactions_merged", "ddr_bvalid_before_queue", "ddr_order_swap",
            "ddr_reads_win_always", "ddr_five_credits", "ddr_stalled_read_blocks_write",
            "ddr_read_words_fixed_delay", "ddr_refresh_rate_stuck", "ddr_refresh_interval_long",
            "ddr_rate_change_restarts_timer", "ddr_act_with_refresh_due", "ddr_refresh_lost",
            "ddr_refresh_before_trp", "ddr_reset_keeps_open_row", "ddr_reset_n_not_low",
            "ddr_old_read_after_reset", "ddr_status_ready_before_axi", "ddr_crossing_loses_word",
            "rand_wrap_size_corner", "rand_stall_loses_beat", "rand_partial_write_hazard",
            "rand_strobe_after_error", "rand_start_with_long_training", "rand_bank_counter_reuse",
            "rand_refresh_with_write_done", "rand_reset_leaves_credit"}))
        begin
            `uvm_fatal("DDR5_FAULT", {"unknown fault ", Fault})
        end
    end

    logic       ReadyDfi;
    logic [3:0] State;
    logic       OpenMeta;
    logic       OpenAxi;
    bit         StaleRead;

    int                  WSt;
    logic [ID_WIDTH-1:0] WIdQ;
    logic [31:0]         WAddrQ;
    int                  WLenQ;
    int                  WSizeQ;
    logic [1:0]          WBurstQ;
    int                  WBeat;
    bit                  WRefBad;
    bit                  WRefEarly;
    bit                  WFullSeen;
    int                  WGap;
    bit                  BDone;
    bit                  BDropped;
    logic [25:0]         BlkAddr;
    logic [31:0]         BlkStrb;
    logic [255:0]        BlkData;
    bit                  PushW;
    logic [314:0]        PushWWord;
    bit                  Held;
    int                  HoldCnt;

    int                  RSt;
    logic [ID_WIDTH-1:0] RIdQ;
    logic [31:0]         RAddrQ;
    int                  RLenQ;
    int                  RSizeQ;
    logic [1:0]          RBurstQ;
    int                  RBeat;
    int                  QBeat;
    bit                  RRefBad;
    bit                  RRefEarly;
    bit                  RFullSeen;
    bit                  RHave;
    logic [255:0]        RBlock;
    int                  Credits;
    bit                  StaleCredit;
    bit                  GrantWrite;
    int                  OpenCnt;

    // Returns the bytes of one beat for a size code.
    function automatic int bytes_of(int Size);
        int Count;
        Count = 1 << Size;
        if (Count > LANES)
        begin
            Count = LANES;
        end
        if (is_fault("axi_size_one_wrong") && (Size == 1))
        begin
            Count = 1;
            hit();
        end
        return Count;
    endfunction

    // Returns the address of one beat of a burst.
    function automatic logic [31:0] beat_addr(logic [31:0] Start, int Len, int Size, logic [1:0] Burst, int Beat,
                                              bit Write);
        int          Count;
        int          Total;
        logic [31:0] Addr;
        logic [31:0] Low;
        Count = bytes_of(Size);
        Addr  = Start;
        if ((Beat != 0) && ((Burst != 2'b00) || is_fault("axi_fixed_address_moves")))
        begin
            Addr = (Start / Count) * Count + Beat * Count;
            if (Burst == 2'b00)
            begin
                hit();
            end
        end
        if ((Burst == 2'b10) && (Beat != 0))
        begin
            Total = Count * (Len + 1);
            Low   = (Start / Total) * Total;
            if ((Addr - Low) >= Total)
            begin
                if (is_fault("axi_wrap_does_not_return") || (is_fault("rand_wrap_size_corner") && (Size == 0)))
                begin
                    hit();
                end
                else
                begin
                    Addr = Addr - Total;
                end
            end
        end
        if (is_fault("axi_carry_stops_at_4k") && Write && (Addr[11] != Start[11]))
        begin
            Addr[11] = Start[11];
            hit();
        end
        return Addr;
    endfunction

    // Returns the block address of a byte address.
    function automatic logic [25:0] blk_of(logic [31:0] Addr);
        logic [25:0] Block;
        Block = Addr[30:5];
        if (is_fault("ddr_bit31_used") && Addr[31])
        begin
            Block[25] = !Block[25];
            hit();
        end
        return Block;
    endfunction

    // Returns the block address of one write beat.
    function automatic logic [25:0] wblk(int Beat);
        return blk_of(beat_addr(WAddrQ, WLenQ, WSizeQ, WBurstQ, Beat, 1'b1));
    endfunction

    // Returns the block address of one read beat.
    function automatic logic [25:0] rblk(int Beat);
        return blk_of(beat_addr(RAddrQ, RLenQ, RSizeQ, RBurstQ, Beat, 1'b0));
    endfunction

    // Moves the assembled block to the request that waits for the queue.
    task automatic close_block();
        if ((BlkStrb != '0) || is_fault("ddr_empty_block_sent"))
        begin
            if (BlkStrb == '0)
            begin
                hit();
            end
            PushWWord = {1'b1, BlkAddr, BlkStrb, BlkData};
            PushW     = 1'b1;
            HoldCnt   = 0;
        end
        BlkStrb = '0;
        BlkData = '0;
        Held    = 1'b0;
    endtask

    // Merges one accepted write beat into the current block.
    task automatic take_beat();
        logic [31:0] Addr;
        int          Count;
        int          Base;
        int          Lower;
        int          Upper;
        int          Shift;
        int          Source;
        int          Offset;
        bit          Skip;
        bit          Force;
        Addr  = beat_addr(WAddrQ, WLenQ, WSizeQ, WBurstQ, WBeat, 1'b1);
        Count = bytes_of(WSizeQ);
        Base  = Addr[4:0] - (Addr % LANES);
        Lower = Addr % LANES;
        Upper = (Addr % LANES) / Count * Count + Count - 1;
        Shift = 0;
        Skip  = 1'b0;
        Force = 1'b0;
        if (!WRefBad && !WRefEarly)
        begin
            if (is_fault("axi_fixed_unaligned_all_lanes") && (WBurstQ == 2'b00) && ((Addr % Count) != 0))
            begin
                Lower = (Addr % LANES) / Count * Count;
                Force = 1'b1;
                hit();
            end
            if (is_fault("axi_narrow_lane_shift") && (Count < LANES) && ((Addr % LANES) >= Count))
            begin
                Shift = (Addr % LANES) / Count * Count;
                hit();
            end
            if (is_fault("axi_unaligned_start_masked") && (WBeat == 0) && ((Addr % Count) != 0))
            begin
                Skip = 1'b1;
                hit();
            end
            if (is_fault("rand_stall_loses_beat") && (WBeat != 0) && (WGap >= 3))
            begin
                Skip = 1'b1;
                hit();
            end
            BlkAddr = blk_of(Addr);
            for (int Lane = Lower; Lane <= Upper; Lane++)
            begin
                Source = Lane - Shift;
                if (is_fault("axi_strobe_ignored") && !WStrb[Source])
                begin
                    Force = 1'b1;
                    hit();
                end
                if (!Skip && (Force || WStrb[Source]))
                begin
                    Offset                = Base + Lane;
                    BlkData[Offset*8+:8] = WData[Source*8+:8];
                    BlkStrb[Offset]       = 1'b1;
                end
            end
            if (WBeat == WLenQ)
            begin
                if (is_fault("ddr_two_transactions_merged") && (BlkStrb != '0))
                begin
                    Held    = 1'b1;
                    HoldCnt = 0;
                    hit();
                end
                else
                begin
                    close_block();
                end
            end
            else if (wblk(WBeat + 1) != BlkAddr)
            begin
                close_block();
            end
        end
        if (WBeat == WLenQ)
        begin
            WSt = 2;
        end
        else
        begin
            WBeat++;
        end
        WGap = 0;
    endtask

    // Drives the current read beat.
    task automatic drive_beat();
        logic [31:0]           Addr;
        logic [DATA_WIDTH-1:0] Data;
        logic [ID_WIDTH-1:0]   Id;
        int                    Count;
        int                    Base;
        int                    Lower;
        int                    Upper;
        int                    Shift;
        bit                    Refused;
        bit                    Error;
        Addr    = beat_addr(RAddrQ, RLenQ, RSizeQ, RBurstQ, RBeat, 1'b0);
        Count   = bytes_of(RSizeQ);
        Base    = Addr[4:0] - (Addr % LANES);
        Lower   = Addr % LANES;
        Upper   = (Addr % LANES) / Count * Count + Count - 1;
        Shift   = 0;
        Data    = '0;
        Refused = RRefBad || RRefEarly;
        Error   = Refused;
        if (Refused)
        begin
            if (is_fault("axi_refused_data_not_zero"))
            begin
                Data = '1;
                hit();
            end
            if (!RRefBad && (is_fault("axi_okay_before_ready") || (is_fault("axi_ready_sampled_per_beat") && OpenAxi)))
            begin
                Error = 1'b0;
                hit();
            end
        end
        else
        begin
            if (is_fault("axi_fixed_unaligned_all_lanes") && (RBurstQ == 2'b00) && ((Addr % Count) != 0))
            begin
                Lower = (Addr % LANES) / Count * Count;
                hit();
            end
            if (is_fault("axi_narrow_lane_shift") && (Count < LANES) && ((Addr % LANES) >= Count))
            begin
                Shift = (Addr % LANES) / Count * Count;
                hit();
            end
            for (int Lane = Lower; Lane <= Upper; Lane++)
            begin
                Data[(Lane-Shift)*8+:8] = RBlock[(Base+Lane)*8+:8];
            end
        end
        if (RFullSeen)
        begin
            Error = 1'b1;
            hit();
        end
        Id = RIdQ;
        if (is_fault("axi_rid_top_bit") && Id[ID_WIDTH-1])
        begin
            Id[ID_WIDTH-1] = 1'b0;
            hit();
        end
        RValid <= 1'b1;
        RData  <= Data;
        RId    <= Id;
        RResp  <= {Error, 1'b0};
        RLast  <= RBeat == RLenQ;
        if (is_fault("axi_rlast_one_early") && (RLenQ > 0))
        begin
            RLast <= RBeat == RLenQ - 1;
            if (RBeat == RLenQ - 1)
            begin
                hit();
            end
        end
    endtask

    // Puts the AXI side into its reset state.
    task automatic axi_reset();
        if (is_fault("ddr_old_read_after_reset") && (RSt == 1) && !RRefBad && !RRefEarly)
        begin
            StaleRead = 1'b1;
        end
        if (is_fault("rand_reset_leaves_credit") && (Credits > 0))
        begin
            Credits     = 4;
            StaleCredit = 1'b1;
        end
        else
        begin
            Credits = 0;
        end
        WSt        = 0;
        RSt        = 0;
        PushW      = 1'b0;
        Held       = 1'b0;
        BlkStrb    = '0;
        BlkData    = '0;
        BDone      = 1'b0;
        GrantWrite = 1'b0;
        OpenCnt    = 0;
        OpenMeta  <= 1'b0;
        OpenAxi   <= 1'b0;
        AWReady   <= 1'b1;
        ARReady   <= !is_fault("axi_arready_low_when_idle");
        WReady    <= is_fault("axi_wready_before_address");
        BValid    <= is_fault("axi_bvalid_in_reset");
        if (is_fault("axi_bvalid_in_reset"))
        begin
            hit();
        end
        BId       <= '0;
        BResp     <= '0;
        RValid    <= 1'b0;
        RId       <= '0;
        RData     <= '0;
        RResp     <= '0;
        RLast     <= 1'b0;
        ReqWrEn   <= 1'b0;
        ReqWrData <= '0;
        RspRdEn   <= 1'b0;
    endtask

    // Takes a finished queue push and a finished queue pop.
    task automatic axi_queues();
        OpenMeta <= ReadyDfi;
        OpenAxi  <= OpenMeta;
        if (is_fault("ddr_status_ready_before_axi"))
        begin
            if (OpenMeta)
            begin
                OpenCnt++;
            end
            OpenAxi <= OpenCnt > 64;
        end
        if (ReqWrEn && !ReqFull)
        begin
            ReqWrEn <= 1'b0;
            if (GrantWrite)
            begin
                PushW = 1'b0;
            end
        end
        if (RspRdEn && !RspEmpty)
        begin
            RBlock  = RspRdData;
            RHave   = 1'b1;
            Credits--;
            RspRdEn <= 1'b0;
        end
    endtask

    // Runs the write address, data and response channels.
    task automatic axi_write();
        bit                  Handshake;
        bit                  Owed;
        bit                  Error;
        logic [ID_WIDTH-1:0] Id;
        Handshake = BValid && BReady;
        if (Handshake)
        begin
            BValid <= 1'b0;
            if (WSt == 1)
            begin
                BDone = 1'b1;
            end
            else
            begin
                WSt = 0;
            end
        end
        if ((WSt == 1) && !WValid)
        begin
            WGap++;
        end
        if ((WSt == 1) && WValid && WReady)
        begin
            take_beat();
        end
        if (AWValid && AWReady)
        begin
            WSt       = 1;
            WIdQ      = AWId;
            WAddrQ    = AWAddr;
            WLenQ     = AWLen;
            WSizeQ    = AWSize;
            WBurstQ   = AWBurst;
            WBeat     = 0;
            WGap      = 0;
            BDone     = 1'b0;
            BDropped  = 1'b0;
            WFullSeen = 1'b0;
            WRefEarly = !OpenAxi;
            WRefBad   = ((AWBurst == 2'b11) && !is_fault("axi_burst_11_accepted")) ||
                        (((1 << AWSize) > LANES) && !is_fault("axi_oversize_accepted"));
            if (OpenAxi && (((AWBurst == 2'b11) && is_fault("axi_burst_11_accepted")) ||
                            (((1 << AWSize) > LANES) && is_fault("axi_oversize_accepted"))))
            begin
                hit();
            end
            if (is_fault("axi_awaddr_bit"))
            begin
                WAddrQ[6] = !WAddrQ[6];
                hit();
            end
            if (Held && !WRefBad && !WRefEarly)
            begin
                if (wblk(0) == BlkAddr)
                begin
                    Held = 1'b0;
                    hit();
                end
                else
                begin
                    close_block();
                end
            end
        end
        if (Held && (WSt != 1))
        begin
            HoldCnt++;
            if ((HoldCnt > 200) || (RSt == 1))
            begin
                close_block();
            end
        end
        if (is_fault("axi_slverr_when_full") && PushW && ReqFull)
        begin
            WFullSeen = 1'b1;
        end
        Owed = (WSt == 2) && (!PushW || is_fault("ddr_bvalid_before_queue") || is_fault("axi_old_data_after_bvalid"));
        if (Owed && PushW && is_fault("ddr_bvalid_before_queue"))
        begin
            hit();
        end
        if (is_fault("axi_bvalid_before_wlast") && (WSt == 1) && (WBeat == WLenQ) && !BDone)
        begin
            Owed = 1'b1;
        end
        if ((WSt == 2) && BDone && !BValid)
        begin
            WSt  = 0;
            Owed = 1'b0;
        end
        if (is_fault("axi_bvalid_drops") && BValid && !BReady && !BDropped)
        begin
            BValid   <= 1'b0;
            BDropped = 1'b1;
            hit();
        end
        else if (Owed && !BValid && !Handshake)
        begin
            if (is_fault("axi_bvalid_waits_for_bready") && !BReady)
            begin
                hit();
            end
            else
            begin
                Error = WRefBad || WRefEarly;
                if (!WRefBad && WRefEarly &&
                    (is_fault("axi_okay_before_ready") || (is_fault("axi_ready_sampled_per_beat") && OpenAxi)))
                begin
                    Error = 1'b0;
                    hit();
                end
                if (WFullSeen)
                begin
                    Error = 1'b1;
                    hit();
                end
                Id = WIdQ;
                if (is_fault("axi_bid_wrong"))
                begin
                    Id[0] = !Id[0];
                    hit();
                end
                if (is_fault("axi_bvalid_before_wlast") && (WSt == 1))
                begin
                    hit();
                end
                BValid <= 1'b1;
                BId    <= Id;
                BResp  <= {Error, 1'b0};
            end
        end
    endtask

    // Runs the read address and data channels.
    task automatic axi_read();
        bit Handshake;
        Handshake = RValid && RReady;
        if (Handshake)
        begin
            if (RBeat == RLenQ)
            begin
                RSt     = 0;
                RValid <= 1'b0;
                RLast  <= 1'b0;
            end
            else
            begin
                if (rblk(RBeat + 1) != rblk(RBeat))
                begin
                    RHave = 1'b0;
                end
                RBeat++;
            end
        end
        if (ARValid && ARReady)
        begin
            RSt       = 1;
            RIdQ      = ARId;
            RAddrQ    = ARAddr;
            RLenQ     = ARLen;
            RSizeQ    = ARSize;
            RBurstQ   = ARBurst;
            RBeat     = 0;
            QBeat     = 0;
            RHave     = 1'b0;
            RFullSeen = 1'b0;
            RRefEarly = !OpenAxi;
            RRefBad   = ((ARBurst == 2'b11) && !is_fault("axi_burst_11_accepted")) ||
                        (((1 << ARSize) > LANES) && !is_fault("axi_oversize_accepted"));
            if (OpenAxi && (((ARBurst == 2'b11) && is_fault("axi_burst_11_accepted")) ||
                            (((1 << ARSize) > LANES) && is_fault("axi_oversize_accepted"))))
            begin
                hit();
            end
            if (is_fault("axi_len_top_bits_ignored") && (ARLen > 15))
            begin
                RLenQ = ARLen[3:0];
                hit();
            end
        end
        if (is_fault("axi_rdata_changes_in_stall") && RValid && !RReady)
        begin
            RData[0] <= !RData[0];
            hit();
        end
        if ((RSt == 1) && (Handshake || !RValid))
        begin
            if (RHave || RRefBad || RRefEarly)
            begin
                drive_beat();
            end
            else
            begin
                RValid <= 1'b0;
            end
        end
        if ((RSt == 1) && !RHave && !RRefBad && !RRefEarly && !RspEmpty && !RspRdEn)
        begin
            RspRdEn <= 1'b1;
        end
    endtask

    // Puts one waiting request into the request queue, reads and writes in turn.
    task automatic axi_grant();
        bit WantWrite;
        bit WantRead;
        int Limit;
        Limit = 4;
        if (is_fault("ddr_five_credits"))
        begin
            Limit = 5;
        end
        WantWrite = PushW;
        WantRead  = (RSt == 1) && !RRefBad && !RRefEarly && (QBeat <= RLenQ);
        if (WantRead && (Credits >= Limit))
        begin
            WantRead = 1'b0;
            if (StaleCredit)
            begin
                hit();
            end
        end
        if (is_fault("axi_old_data_after_bvalid") && PushW && (WSt != 1) && (HoldCnt < 64))
        begin
            HoldCnt++;
            WantWrite = 1'b0;
        end
        if (is_fault("ddr_stalled_read_blocks_write") && WantWrite && RValid && !RReady)
        begin
            WantWrite = 1'b0;
            hit();
        end
        if (is_fault("axi_slverr_when_full") && WantRead && ReqFull)
        begin
            RFullSeen = 1'b1;
        end
        if (!ReqWrEn && !ReqFull && (WantWrite || WantRead))
        begin
            if (WantWrite && WantRead)
            begin
                if (is_fault("ddr_reads_win_always"))
                begin
                    WantWrite = 1'b0;
                    if (!GrantWrite)
                    begin
                        hit();
                    end
                end
                else if (GrantWrite)
                begin
                    WantWrite = 1'b0;
                end
            end
            GrantWrite = WantWrite;
            ReqWrEn   <= 1'b1;
            if (WantWrite)
            begin
                ReqWrData <= PushWWord;
            end
            else
            begin
                ReqWrData <= {1'b0, rblk(QBeat), 32'h0, 256'h0};
                if (is_fault("axi_old_data_after_bvalid") && PushW && (PushWWord[313:288] == rblk(QBeat)))
                begin
                    HoldCnt = 64;
                    hit();
                end
                if (Credits == 4)
                begin
                    hit();
                end
                Credits++;
                QBeat++;
                while ((QBeat <= RLenQ) && (rblk(QBeat) == rblk(QBeat - 1)))
                begin
                    QBeat++;
                end
            end
        end
    endtask

    // Starts the AXI outputs in their reset state.
    initial
    begin
        axi_reset();
    end

    // Runs the AXI port on its clock.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            axi_reset();
        end
        else
        begin
            axi_queues();
            axi_write();
            axi_read();
            axi_grant();
            AWReady <= WSt == 0;
            ARReady <= RSt == 0;
            WReady  <= (WSt == 1) && !PushW;
            if (is_fault("axi_wready_before_address") && (WSt == 0))
            begin
                WReady <= 1'b1;
                hit();
            end
            if (is_fault("axi_arready_low_when_idle") && (RSt == 0))
            begin
                ARReady <= ARValid;
                if (!ARValid)
                begin
                    hit();
                end
            end
        end
    end

    logic [31:0] Regs [24];
    logic [3:0]  StateMeta;
    logic [3:0]  StateSync;
    logic        OpenApbMeta;
    logic        OpenApb;
    bit          LastErr;

    // Returns the implemented bits of a register, zero for an unmapped one.
    function automatic logic [31:0] mask_of(int Idx);
        // Selects the field width of each register.
        case (Idx)
            0, 2:                   return 32'h1;
            1:                      return 32'hF1;
            4, 5, 6:                return 32'h1FFFFF;
            7, 10, 12, 22:          return 32'h1FF;
            8, 9, 11:               return 32'h1F;
            16, 17, 18, 19, 20, 21: return 32'h3F;
            23:                     return 32'hFFF;
            default:                return 32'h0;
        endcase
    endfunction

    // Returns the reset value of a register.
    function automatic logic [31:0] reset_of(int Idx);
        // Selects the value that each register has after reset.
        case (Idx)
            4:       return 80000;
            5:       return 1600000;
            6:       return 800;
            7:       return 119;
            8:       return 2;
            9:       return 7;
            10:      return 401;
            11:      return 13;
            12:      return 257;
            16:      return 7;
            17:      return 20;
            18:      if (is_fault("apb_reset_value_trda")) return 11; else return 10;
            19:      return 27;
            20:      return 12;
            21:      return 9;
            22:      return 118;
            23:      return 780;
            default: return 0;
        endcase
    endfunction

    // Returns a timing register as a count of controller clocks.
    function automatic int reg_count(int Idx);
        return int'(Regs[Idx] & mask_of(Idx));
    endfunction

    // Returns the value that a read of STATUS shows.
    function automatic logic [31:0] status_word();
        logic [3:0] Code;
        Code = StateSync;
        if ((Code == 11) && !OpenApb)
        begin
            if (is_fault("ddr_status_ready_before_axi"))
            begin
                hit();
            end
            else
            begin
                Code = 10;
            end
        end
        if (is_fault("init_state_code") && (Code == 5))
        begin
            Code = 13;
            hit();
        end
        return {24'h0, Code, 3'h0, Code == 11};
    endfunction

    // Tells whether an access must answer with an error.
    function automatic bit apb_error(int Idx, bit Write);
        bit Locked;
        if (PAddr[1:0] != 2'b00)
        begin
            if (!is_fault("apb_unaligned_accepted"))
            begin
                return 1'b1;
            end
            hit();
        end
        if (mask_of(Idx) == 0)
        begin
            if (!is_fault("apb_unmapped_no_error"))
            begin
                return 1'b1;
            end
            hit();
            return 1'b0;
        end
        if (!Write)
        begin
            return 1'b0;
        end
        if (Idx == 1)
        begin
            if (!is_fault("apb_status_write_no_error"))
            begin
                return 1'b1;
            end
            hit();
            return 1'b0;
        end
        Locked = Regs[0][0] && (Idx != 2);
        if (Locked && is_fault("apb_lock_missing"))
        begin
            Locked = 1'b0;
            hit();
        end
        if (Regs[0][0] && (Idx == 2) && is_fault("apb_refresh_locked"))
        begin
            Locked = 1'b1;
            hit();
        end
        return Locked;
    endfunction

    // Writes the strobed bytes of a register.
    task automatic apb_store(int Idx);
        logic [31:0] Value;
        logic [3:0]  Strobe;
        if ((Idx >= 24) || (Idx == 1) || (mask_of(Idx) == 0))
        begin
            return;
        end
        Strobe = PStrb;
        if ((Strobe != 4'hF) && (is_fault("apb_strobe_ignored") || (is_fault("rand_strobe_after_error") && LastErr)))
        begin
            Strobe = 4'hF;
            hit();
        end
        Value = Regs[Idx];
        for (int Lane = 0; Lane < 4; Lane++)
        begin
            if (Strobe[Lane])
            begin
                Value[Lane*8+:8] = PWData[Lane*8+:8];
            end
        end
        if (!is_fault("apb_unused_bit_stored"))
        begin
            Value = Value & mask_of(Idx);
        end
        Regs[Idx] <= Value;
    endtask

    // Puts the registers and the APB outputs into their reset state.
    task automatic apb_reset();
        for (int Idx = 0; Idx < 24; Idx++)
        begin
            if (is_fault("apb_reset_keeps_value") && (Idx == 16))
            begin
                if (!$isunknown(Regs[Idx]) && (Regs[Idx] != reset_of(Idx)))
                begin
                    hit();
                end
            end
            else
            begin
                Regs[Idx] <= reset_of(Idx);
            end
        end
        StateMeta   <= '0;
        StateSync   <= '0;
        OpenApbMeta <= 1'b0;
        OpenApb     <= 1'b0;
        PRData      <= '0;
        PSlvErr     <= 1'b0;
        PReady      <= 1'b1;
        LastErr      = 1'b0;
    endtask

    // Gives every register its reset value before the first clock.
    initial
    begin
        for (int Idx = 0; Idx < 24; Idx++)
        begin
            Regs[Idx] = reset_of(Idx);
        end
        PRData  = '0;
        PSlvErr = 1'b0;
        PReady  = 1'b1;
    end

    // Runs the APB port on its clock.
    always @(posedge PClk or negedge rst)
    begin
        if (!rst)
        begin
            apb_reset();
        end
        else
        begin
            int          Idx;
            bit          Error;
            logic [31:0] Value;
            Idx          = PAddr[11:2];
            StateMeta   <= State;
            StateSync   <= StateMeta;
            OpenApbMeta <= OpenAxi;
            OpenApb     <= OpenApbMeta;
            if (PSel && !PEnable)
            begin
                Error = apb_error(Idx, PWrite);
                Value = '0;
                if (!PWrite && !Error && (mask_of(Idx) != 0))
                begin
                    if (Idx == 1)
                    begin
                        Value = status_word();
                    end
                    else
                    begin
                        Value = Regs[Idx];
                        if ((Value & ~mask_of(Idx)) != 0)
                        begin
                            hit();
                        end
                        if ((Idx == 18) && is_fault("apb_reset_value_trda") && (Value == 11))
                        begin
                            hit();
                        end
                    end
                end
                if (is_fault("apb_write_in_setup") && PWrite && !Error)
                begin
                    apb_store(Idx);
                    hit();
                    Error = (Idx == 0) && PStrb[0] && PWData[0];
                end
                PRData  <= Value;
                PSlvErr <= Error;
                if (is_fault("apb_pready_low"))
                begin
                    PReady <= 1'b0;
                    hit();
                end
            end
            else if (PSel && PEnable)
            begin
                if (!PReady)
                begin
                    PReady <= 1'b1;
                end
                else
                begin
                    if (PWrite && !PSlvErr && !is_fault("apb_write_in_setup"))
                    begin
                        apb_store(Idx);
                    end
                    LastErr  = PSlvErr;
                    PSlvErr <= 1'b0;
                end
            end
        end
    end

    int           Now;
    bit           RstNVal;
    logic [3:0]   IdleCsN;
    logic [13:0]  IdleCa;
    bit           StartMeta;
    bit           StartSync;
    logic [314:0] ReqQ [$];
    logic [255:0] RspQ [$];
    logic [143:0] WrSched [int];
    bit           Swapped;
    int           WriteCount;
    bit           RefOn;
    int           Timer;
    int           Pending;
    bit           PrevRate;
    bit           WriteDoneRef;
    int           ActOk [16];
    int           ActTrue [16];
    int           LastRd;
    int           LastWr;
    int           LastWrGroup [4];
    bit           Open;
    logic [314:0] OpenReq;
    bit           PrevWrite;
    logic [25:0]  PrevBlk;
    bit           HalfRead;
    logic [127:0] LowWord;
    logic [255:0] LastBlock;
    int           DropResp;
    int           Lat1;
    int           Lat2;
    int           Lat1Seen;
    int           ValidWords;
    int           IssueQ [$];
    int           CaptureQ [$];
    int           MpcCs;

    // Collects one read word and queues each completed block for the AXI side.
    task automatic read_word(logic [127:0] Word);
        logic [255:0] Block;
        if (!HalfRead)
        begin
            LowWord  = Word;
            HalfRead = 1'b1;
            return;
        end
        HalfRead = 1'b0;
        Block    = {Word, LowWord};
        if (DropResp > 0)
        begin
            DropResp--;
            return;
        end
        if (StaleRead)
        begin
            Block     = LastBlock;
            StaleRead = 1'b0;
            hit();
        end
        LastBlock = Block;
        RspQ.push_back(Block);
    endtask

    // Takes the read words by their valid, or at a learned fixed delay when that fault is planted.
    task automatic read_port();
        if (!is_fault("ddr_read_words_fixed_delay"))
        begin
            if (DfiRdValid)
            begin
                read_word(DfiRdData);
            end
        end
        else if ((CaptureQ.size() > 0) && (Now >= CaptureQ[0]))
        begin
            void'(CaptureQ.pop_front());
            if (DfiRdValid !== 1'b1)
            begin
                hit();
            end
            read_word(DfiRdData);
        end
        else if ((ValidWords > 0) && DfiRdValid)
        begin
            ValidWords--;
            if (!HalfRead)
            begin
                Lat1Seen = Now - IssueQ[0];
            end
            else
            begin
                Lat1 = Lat1Seen;
                Lat2 = Now - IssueQ.pop_front();
            end
            read_word(DfiRdData);
        end
    endtask

    // Takes one word from the request queue.
    task automatic request_port();
        int Depth;
        Depth = 1;
        if (is_fault("ddr_order_swap") && !Swapped)
        begin
            Depth = 2;
        end
        if (ReqQ.size() == 0)
        begin
            Swapped = 1'b0;
        end
        if (ReqRdEn && !ReqEmpty)
        begin
            ReqRdEn <= 1'b0;
            if (ReqRdData[314])
            begin
                WriteCount++;
            end
            if (is_fault("ddr_crossing_loses_word") && ReqRdData[314] && (WriteCount == 5))
            begin
                hit();
            end
            else if (is_fault("ddr_order_swap") && (ReqQ.size() == 1) && !Swapped)
            begin
                ReqQ.push_front(ReqRdData);
                Swapped = 1'b1;
                hit();
            end
            else
            begin
                ReqQ.push_back(ReqRdData);
            end
        end
        else if (!ReqRdEn && !ReqEmpty && (ReqQ.size() < Depth))
        begin
            ReqRdEn <= 1'b1;
        end
    endtask

    // Advances the refresh interval timer.
    task automatic refresh_timer();
        bit Rate;
        int Limit;
        Rate = Regs[2][0];
        if (RefOn)
        begin
            Timer++;
            if ((Rate != PrevRate) && is_fault("ddr_rate_change_restarts_timer"))
            begin
                Timer = 0;
                hit();
            end
            Limit = reg_count(23);
            if (Rate)
            begin
                if (is_fault("ddr_refresh_rate_stuck"))
                begin
                    if (Timer >= Limit)
                    begin
                        hit();
                    end
                end
                else
                begin
                    Limit = 2 * Limit;
                end
            end
            if (is_fault("ddr_refresh_interval_long"))
            begin
                if (Timer >= Limit)
                begin
                    hit();
                end
                Limit = Limit + Limit / 8;
            end
            if (Timer >= Limit)
            begin
                Timer = 0;
                if (is_fault("ddr_refresh_lost") && Open)
                begin
                    hit();
                end
                else
                begin
                    Pending++;
                    if (is_fault("rand_refresh_with_write_done") && Open && OpenReq[314])
                    begin
                        WriteDoneRef = 1'b1;
                    end
                end
            end
        end
        PrevRate = Rate;
    endtask

    // Moves to the next controller clock and gives it the idle levels and the data traffic.
    task automatic tick();
        @(posedge DfiClk);
        Now++;
        DfiResetN <= RstNVal;
        DfiCsN    <= IdleCsN;
        DfiCa     <= {4{IdleCa}};
        if (WrSched.exists(Now))
        begin
            DfiWrEn                <= 1'b1;
            {DfiWrMask, DfiWrData} <= WrSched[Now];
            WrSched.delete(Now);
        end
        else
        begin
            DfiWrEn   <= 1'b0;
            DfiWrMask <= '0;
            DfiWrData <= '0;
        end
        StartSync = StartMeta;
        StartMeta = Regs[0][0];
        read_port();
        if (RspWrEn)
        begin
            RspWrEn <= 1'b0;
        end
        else if ((RspQ.size() > 0) && !RspFull)
        begin
            RspWrData <= RspQ.pop_front();
            RspWrEn   <= 1'b1;
        end
        request_port();
        refresh_timer();
    endtask

    // Moves forward at least one clock, up to the given clock.
    task automatic go(int Until);
        do
        begin
            tick();
        end
        while (Now < Until);
    endtask

    // Sends a command, in two halves or in one, in the current clock.
    task automatic send(logic [13:0] First, logic [13:0] Second, bit TwoCycle);
        logic [13:0] FirstHeld;
        logic [13:0] SecondHeld;
        if (is_fault("ddr_ca13_high"))
        begin
            First[13] = 1'b1;
            if (TwoCycle)
            begin
                Second[13] = 1'b1;
            end
            hit();
        end
        FirstHeld  = First;
        SecondHeld = Second;
        if (is_fault("ddr_ca_half_not_held"))
        begin
            FirstHeld  = '1;
            SecondHeld = '1;
            hit();
        end
        DfiCsN <= 4'b1110;
        DfiCa  <= {SecondHeld, Second, FirstHeld, First};
    endtask

    // Sends a multicycle MPC with its CS_n low clock at the given clock or later.
    task automatic mpc(logic [7:0] Op, int Cs);
        logic [13:0] Code;
        Code = {1'b0, Op, 5'b01111};
        go(Cs - 1);
        IdleCa  = '1;
        DfiCa  <= {4{Code}};
        tick();
        MpcCs   = Now;
        DfiCa  <= {4{Code}};
        DfiCsN <= 4'b0000;
        if (is_fault("init_mpc_one_clock_cs"))
        begin
            DfiCsN <= 4'b1110;
            hit();
        end
        tick();
        DfiCa <= {4{Code}};
    endtask

    // Writes the five mode registers and waits for the mode register set time.
    task automatic mode_writes();
        logic [7:0] Address [5];
        logic [7:0] Value [5];
        string      Name [5];
        logic [7:0] Wrong [5];
        int         Last;
        Address = '{8'd0, 8'd4, 8'd5, 8'd6, 8'd8};
        Value   = '{8'h08, 8'h00, 8'h20, 8'h00, 8'h08};
        Wrong   = '{8'h00, 8'h10, 8'h00, 8'h01, 8'h09};
        Name    = '{"init_mr0_wrong", "init_mr4_wrong", "init_mr5_wrong", "init_mr6_wrong", "init_mr8_wrong"};
        State  <= 7;
        Last    = Now + 1 - reg_count(8);
        for (int Idx = 0; Idx < 5; Idx++)
        begin
            go(Last + reg_count(8));
            Last = Now;
            if (is_fault(Name[Idx]))
            begin
                Value[Idx] = Wrong[Idx];
                hit();
            end
            if (is_fault("init_mrw_before_stage1"))
            begin
                hit();
            end
            send({1'b0, Address[Idx], 5'b00101}, {6'h0, Value[Idx]}, 1'b1);
        end
        if (is_fault("init_tmrd_short"))
        begin
            go(Last + 1);
            hit();
        end
        else
        begin
            go(Last + reg_count(9));
        end
    endtask

    // Runs one training handshake.
    task automatic train(bit Stage);
        int Waited;
        Waited      = 0;
        TrainReq   <= 1'b1;
        TrainStage <= Stage;
        forever
        begin
            tick();
            if (TrainDone)
            begin
                break;
            end
            Waited++;
            if (is_fault("train_command_during_request") && (Waited == 2))
            begin
                send(14'h0013, '1, 1'b0);
                hit();
            end
            if (is_fault("train_ready_without_done") && (Waited == 200))
            begin
                hit();
                break;
            end
            if (is_fault("rand_start_with_long_training") && !Stage && (Waited == 24))
            begin
                hit();
                break;
            end
        end
        TrainReq <= 1'b0;
        if (is_fault("train_request_ignores_done_low"))
        begin
            hit();
        end
        else
        begin
            do
            begin
                tick();
            end
            while (TrainDone);
        end
    endtask

    // Returns the bank of a request as it is sent, bank group above bank.
    function automatic logic [3:0] bank_of(logic [314:0] Req);
        logic [1:0] Group;
        Group = Req[289:288];
        if (is_fault("ddr_bank_group_swap"))
        begin
            Group = {Group[0], Group[1]};
            if (Group[0] != Group[1])
            begin
                hit();
            end
        end
        return {Group, Req[297:296]};
    endfunction

    // Returns the index of the counter that holds the activate time of a bank.
    function automatic int counter_of(logic [3:0] Bank);
        if (is_fault("rand_bank_counter_reuse"))
        begin
            return int'(Bank[2:0]);
        end
        return int'(Bank);
    endfunction

    // Sends the READ or WRITE with auto-precharge of an open request.
    task automatic column(logic [314:0] Req, int ActAt);
        logic [3:0]   Bank;
        logic [5:0]   Col;
        logic [31:0]  Strobe;
        logic [255:0] Data;
        logic [15:0]  Mask0;
        logic [15:0]  Mask1;
        logic [127:0] Word0;
        logic [127:0] Word1;
        logic         WrP;
        logic         NoAp;
        int           Idx;
        int           Recover;
        int           RecoverTrue;
        int           First;
        Bank   = bank_of(Req);
        Idx    = counter_of(Bank);
        Col    = Req[295:290];
        Strobe = Req[287:256];
        Data   = Req[255:0];
        NoAp   = 1'b0;
        if (is_fault("ddr_column_bit_stuck") && Col[0])
        begin
            Col[0] = 1'b0;
            hit();
        end
        if (is_fault("ddr_no_auto_precharge"))
        begin
            NoAp = 1'b1;
            hit();
        end
        if (Req[314])
        begin
            if (is_fault("rand_partial_write_hazard") && PrevWrite && (PrevBlk == Req[313:288]) && !(&Strobe))
            begin
                Strobe = '1;
                hit();
            end
            WrP = &Strobe;
            if (is_fault("ddr_wrp_always_high") && !WrP)
            begin
                WrP = 1'b1;
                hit();
            end
            send({4'h0, Bank, 1'b1, 5'b01101}, {2'b0, WrP, NoAp, 2'b0, Col, 2'b0}, 1'b1);
            LastWr                = Now;
            LastWrGroup[Bank[3:2]] = Now;
            Word0 = Data[127:0];
            Word1 = Data[255:128];
            Mask0 = Strobe[15:0];
            Mask1 = Strobe[31:16];
            if (is_fault("ddr_write_word_swap"))
            begin
                Word0 = Data[255:128];
                Word1 = Data[127:0];
                Mask0 = Strobe[31:16];
                Mask1 = Strobe[15:0];
                hit();
            end
            if (is_fault("ddr_mask_inverted"))
            begin
                Mask0 = ~Mask0;
                Mask1 = ~Mask1;
                hit();
            end
            First = Now + 5;
            if (is_fault("ddr_write_data_one_clock_late"))
            begin
                First = Now + 6;
                hit();
            end
            WrSched[First]     = {Mask0, Word0};
            WrSched[First + 1] = {Mask1, Word1};
            RecoverTrue = reg_count(19);
            Recover     = RecoverTrue;
            if (is_fault("ddr_twra_short"))
            begin
                Recover = Recover - 1;
            end
            if (is_fault("ddr_twra_register_ignored"))
            begin
                Recover = 27;
            end
        end
        else
        begin
            send({4'h0, Bank, 1'b1, 5'b11101}, {3'b0, NoAp, 2'b0, Col, 2'b0}, 1'b1);
            LastRd = Now;
            if (is_fault("ddr_read_words_fixed_delay"))
            begin
                if (Lat2 > 0)
                begin
                    CaptureQ.push_back(Now + Lat1);
                    CaptureQ.push_back(Now + Lat2);
                end
                else
                begin
                    ValidWords += 2;
                    IssueQ.push_back(Now);
                end
            end
            RecoverTrue = reg_count(18);
            Recover     = RecoverTrue;
            if (is_fault("ddr_trda_short"))
            begin
                Recover = Recover - 1;
            end
        end
        ActOk[Idx]    = later(ActAt + reg_count(17) - int'(is_fault("ddr_trc_short")), Now + Recover);
        ActTrue[Bank] = later(ActTrue[Bank], Now + RecoverTrue);
        PrevWrite     = Req[314];
        PrevBlk       = Req[313:288];
        Open          = 1'b0;
    endtask

    // Opens the row of the oldest request and then sends its column command.
    task automatic serve();
        logic [3:0]  Bank;
        logic [15:0] Row;
        int          ActAt;
        int          Used;
        int          True;
        int          Rcd;
        int          WtrL;
        int          WtrS;
        OpenReq = ReqQ.pop_front();
        Open    = 1'b1;
        Bank    = bank_of(OpenReq);
        Row     = OpenReq[313:298];
        if (is_fault("ddr_row_bit_swap") && (Row[0] != Row[1]))
        begin
            Row[1:0] = {Row[0], Row[1]};
            hit();
        end
        if ((Now < ActTrue[Bank]) || (is_fault("ddr_act_with_refresh_due") && (Pending > 0)))
        begin
            hit();
        end
        send({4'h0, Bank, Row[3:0], 2'b00}, {2'b0, Row[15:4]}, 1'b1);
        ActAt                 = Now;
        ActOk[counter_of(Bank)] = Now + reg_count(17) - int'(is_fault("ddr_trc_short"));
        ActTrue[Bank]         = Now + reg_count(17);
        Rcd  = reg_count(16) - int'(is_fault("ddr_trcd_short"));
        WtrL = reg_count(20) - int'(is_fault("ddr_twtrl_short"));
        WtrS = reg_count(21) - int'(is_fault("ddr_twtrs_short"));
        Used = ActAt + Rcd;
        True = ActAt + reg_count(16);
        if (OpenReq[314])
        begin
            Used = later(Used, LastRd + 4);
            True = later(True, LastRd + 4);
        end
        else
        begin
            Used = later(Used, later(LastWr + WtrS, LastWrGroup[Bank[3:2]] + WtrL));
            True = later(True, later(LastWr + reg_count(21), LastWrGroup[Bank[3:2]] + reg_count(20)));
        end
        go(Used);
        if (Now < True)
        begin
            hit();
        end
        column(OpenReq, ActAt);
    endtask

    // Sends REFab and blocks every bank for the refresh cycle time.
    task automatic refresh();
        int Cycle;
        Cycle = reg_count(22);
        if (is_fault("ddr_trfc_register_ignored"))
        begin
            Cycle = 118;
        end
        send(14'h0013, '1, 1'b0);
        for (int Bank = 0; Bank < 16; Bank++)
        begin
            ActOk[Bank]   = Now + Cycle;
            ActTrue[Bank] = Now + reg_count(22);
        end
    endtask

    // Serves refresh and requests in queue order after initialization.
    task automatic schedule();
        int Gate;
        int True;
        forever
        begin
            tick();
            Gate = 0;
            True = 0;
            for (int Bank = 0; Bank < 16; Bank++)
            begin
                Gate = later(Gate, ActOk[Bank]);
                True = later(True, ActTrue[Bank]);
            end
            if (is_fault("ddr_refresh_before_trp"))
            begin
                Gate = Gate - 6;
            end
            if (WriteDoneRef && (Gate > LastWr + 7))
            begin
                Gate = LastWr + 7;
            end
            if ((Pending > 0) && (Now >= Gate))
            begin
                if (Now < True)
                begin
                    hit();
                end
                refresh();
                Pending--;
                WriteDoneRef = 1'b0;
            end
            else if ((ReqQ.size() > 0) && ((Pending == 0) || is_fault("ddr_act_with_refresh_due")))
            begin
                if (!(is_fault("ddr_order_swap") && (ReqQ.size() == 1) && !Swapped && !ReqEmpty) &&
                    (Now >= ActOk[bank_of(ReqQ[0])]))
                begin
                    serve();
                end
            end
        end
    endtask

    // Runs the initialization sequence from Start to Ready, then the scheduler.
    task automatic dfi_flow();
        int         Count;
        int         Mark;
        int         DllAt;
        logic [7:0] First;
        logic [7:0] Second;
        do
        begin
            tick();
        end
        while (!StartSync);
        State <= 1;
        Count  = reg_count(4);
        if (is_fault("init_real_tinit1_short"))
        begin
            Count = Count - Count / 10;
        end
        go(Now + Count);
        if (is_fault("init_real_tinit1_short"))
        begin
            hit();
        end
        RstNVal    = 1'b1;
        DfiResetN <= 1'b1;
        State     <= 2;
        Count      = reg_count(5);
        if (is_fault("init_real_tinit3_short"))
        begin
            Count = Count - Count / 10;
        end
        go(Now + Count);
        if (is_fault("init_real_tinit3_short"))
        begin
            hit();
        end
        State   <= 3;
        IdleCsN  = '1;
        DfiCsN  <= '1;
        go(Now + reg_count(6));
        DfiCsN <= '0;
        Count   = reg_count(7);
        if (is_fault("init_txpr_short"))
        begin
            Count = Count / 2;
            hit();
        end
        if (is_fault("init_ca_low_before_txpr"))
        begin
            IdleCa = '0;
            hit();
        end
        go(Now + Count);
        State  <= 4;
        First   = 8'h80;
        Second  = 8'h02;
        if (is_fault("init_mr13_code"))
        begin
            First = 8'h81;
            hit();
        end
        if (is_fault("init_mpc_order"))
        begin
            First  = 8'h02;
            Second = 8'h80;
            hit();
        end
        mpc(First, Now + 2);
        mpc(Second, MpcCs + 7);
        DllAt  = MpcCs;
        State <= 5;
        mpc(8'h05, MpcCs + 7);
        Count = reg_count(10);
        if (is_fault("init_zqcal_short"))
        begin
            Count = Count / 2;
            hit();
        end
        mpc(8'h04, MpcCs + Count);
        go(MpcCs + reg_count(11));
        if (is_fault("init_mrw_before_stage1"))
        begin
            mode_writes();
        end
        State <= 6;
        train(1'b0);
        if (!is_fault("init_mrw_before_stage1"))
        begin
            mode_writes();
        end
        State <= 8;
        tick();
        Mark = DllAt + reg_count(12);
        if (Now < Mark)
        begin
            if (is_fault("init_stage2_before_tdllk"))
            begin
                hit();
            end
            else
            begin
                go(Mark);
            end
        end
        State <= 9;
        if (is_fault("init_ready_early"))
        begin
            State    <= 11;
            ReadyDfi <= 1'b1;
            hit();
        end
        train(1'b1);
        if (!is_fault("init_ready_early"))
        begin
            State <= 10;
        end
        go(Now + 1);
        if (is_fault("init_no_first_refresh"))
        begin
            hit();
        end
        else
        begin
            refresh();
        end
        RefOn = 1'b1;
        Timer = 0;
        Count = reg_count(22);
        if (is_fault("ddr_trfc_register_ignored"))
        begin
            Count = 118;
            if (reg_count(22) > 118)
            begin
                hit();
            end
        end
        go(Now + Count);
        State    <= 11;
        ReadyDfi <= 1'b1;
        if (Open)
        begin
            hit();
            if (!OpenReq[314])
            begin
                DropResp++;
            end
            tick();
            column(OpenReq, Now);
        end
        schedule();
    endtask

    // Puts the command and data side into its reset state.
    task automatic dfi_reset();
        if (is_fault("ddr_reset_n_not_low") && (DfiResetN === 1'b1))
        begin
            hit();
        end
        else
        begin
            DfiResetN <= 1'b0;
        end
        DfiCsN     <= '0;
        DfiCa      <= '1;
        DfiWrEn    <= 1'b0;
        DfiWrData  <= '0;
        DfiWrMask  <= '0;
        TrainReq   <= 1'b0;
        TrainStage <= 1'b0;
        ReqRdEn    <= 1'b0;
        RspWrEn    <= 1'b0;
        RspWrData  <= '0;
        State      <= '0;
        ReadyDfi   <= 1'b0;
        if (!is_fault("ddr_reset_keeps_open_row"))
        begin
            Open = 1'b0;
        end
        RstNVal      = 1'b0;
        IdleCsN      = '0;
        IdleCa       = '1;
        StartMeta    = 1'b0;
        StartSync    = 1'b0;
        Swapped      = 1'b0;
        WriteCount   = 0;
        RefOn        = 1'b0;
        Timer        = 0;
        Pending      = 0;
        PrevRate     = 1'b0;
        WriteDoneRef = 1'b0;
        LastRd       = Now - 1000;
        LastWr       = Now - 1000;
        PrevWrite    = 1'b0;
        HalfRead     = 1'b0;
        DropResp     = 0;
        Lat1         = 0;
        Lat2         = 0;
        ValidWords   = 0;
        ReqQ.delete();
        RspQ.delete();
        WrSched.delete();
        IssueQ.delete();
        CaptureQ.delete();
        for (int Group = 0; Group < 4; Group++)
        begin
            LastWrGroup[Group] = Now - 1000;
        end
        for (int Bank = 0; Bank < 16; Bank++)
        begin
            ActOk[Bank]   = 0;
            ActTrue[Bank] = 0;
        end
    endtask

    // Restarts the command and data side on every reset.
    initial
    begin
        forever
        begin
            dfi_reset();
            wait (rst === 1'b1);
            fork
                begin
                    fork
                        dfi_flow();
                        @(negedge rst);
                    join_any
                    disable fork;
                end
            join
        end
    end

endmodule
