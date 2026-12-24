
import shared_pkg::*;

// Instantiated in fetch_stage as ICache and in memory_stage as DCache.
module cache
#(
    parameter int  DATA_WIDTH   = 32,
    parameter int  ADDR_WIDTH   = 32,
    parameter int  TOTAL_LINES  = 32,
    parameter int  WAY          = 1,
    parameter int  LINE_WORDS   = 4,
    parameter bit  READ_ONLY    = 1'b0,
    parameter int  AXI_SIZE     = 4
)
(
    input  logic                  clk,
    input  logic                  rst,

    input  logic [ADDR_WIDTH-1:0] CPUAddr,
    input  logic [DATA_WIDTH-1:0] CPUWriteData,
    input  logic [(DATA_WIDTH/8)-1:0] CPUByteEn,
    input  logic                  CPUWriteEn,
    input  logic                  CPUReadEn,
    output logic [DATA_WIDTH-1:0] CPUReadData,
    output logic                  CacheHit,
    input  logic                  CPUHold,
    output logic                  CPUBusError,

    input  logic                  CPUFlushAll,
    input  logic                  CPUInvalidateAll,
    output logic                  CPUFlushDone,
    output logic                  CPUInvalidateDone,

    output logic [ADDR_WIDTH-1:0] MAWAddr,
    output logic [7:0]            MAWLen,
    output logic [AXI_SIZE-1:0]   MAWSize,
    output axi_burst_t            MAWBurst,
    output logic                  MAWValid,
    input  logic                  MAWReady,

    output logic [DATA_WIDTH-1:0] MWData,
    output logic [(DATA_WIDTH/8)-1:0] MWStrb,
    output logic                  MWLast,
    output logic                  MWValid,
    input  logic                  MWReady,

    output logic                  MBReady,
    input  axi_resp_t             MBResp,
    input  logic                  MBValid,

    output logic [ADDR_WIDTH-1:0] MARAddr,
    output logic [7:0]            MARLen,
    output logic [AXI_SIZE-1:0]   MARSize,
    output axi_burst_t            MARBurst,
    output logic                  MARValid,
    input  logic                  MARReady,

    output logic                  MRReady,
    input  logic [DATA_WIDTH-1:0] MRRData,
    input  axi_resp_t             MRRResp,
    input  logic                  MRRLast,
    input  logic                  MRRValid
);

    localparam int DATA_BYTES  = DATA_WIDTH / 8;
    localparam int SETS        = TOTAL_LINES / WAY;
    localparam int LINE_BYTES  = LINE_WORDS * DATA_BYTES;
    localparam int TRANSFER_SIZE = $clog2(DATA_BYTES);
    localparam int BYTE_OFF_W  = (DATA_BYTES  > 1)  ? $clog2(DATA_BYTES)  : 0;
    localparam int OFF_W       = (LINE_BYTES  > 1)  ? $clog2(LINE_BYTES)  : 0;
    localparam int IDX_W_RAW   = (SETS        > 1)  ? $clog2(SETS)        : 0;
    localparam int IDX_W       = (IDX_W_RAW   > 0)  ? IDX_W_RAW           : 1;
    localparam int WAY_W       = (WAY         > 1)  ? $clog2(WAY)         : 1;
    localparam int WORD_W_RAW  = (LINE_WORDS  > 1)  ? $clog2(LINE_WORDS)  : 0;
    localparam int WORD_W      = (WORD_W_RAW  > 0)  ? WORD_W_RAW          : 1;
    localparam int TAG_W       = ADDR_WIDTH - OFF_W - IDX_W_RAW;

    generate
        if(TAG_W < 1)
        begin:gen_bad_geometry
            $error("cache: ADDR_WIDTH leaves no tag bits for this line size and set count");
        end:gen_bad_geometry
    endgenerate

    generate
        if(SETS * LINE_BYTES > 4096)
        begin:gen_index_beyond_page
            $error("cache: index bits leave the 4 KiB page offset");
        end:gen_index_beyond_page
    endgenerate

    logic valid_reg [SETS][WAY];
    logic valid [SETS][WAY];
    logic dirty_reg [SETS][WAY];
    logic [TAG_W-1:0] tags_reg [SETS][WAY];
    logic [DATA_WIDTH-1:0] data_reg [SETS][WAY][LINE_WORDS];
    logic                  data_we;
    logic [IDX_W-1:0]      data_idx;
    logic [WAY_W-1:0]      data_way;
    logic [WORD_W-1:0]     data_word;
    logic [DATA_WIDTH-1:0] data_wdata;
    logic [DATA_BYTES-1:0] data_be;
    logic [IDX_W-1:0]      rd_idx;
    logic [WAY_W-1:0]      rd_way;
    logic [WORD_W-1:0]     rd_word;
    logic [DATA_WIDTH-1:0] rd_data;
    logic [DATA_WIDTH-1:0] rt_data_reg;
    logic                  tag_we;
    logic [WAY_W-1:0]      fill_way;
    logic [WORD_W-1:0] counter_reg;
    logic [WORD_W-1:0] counter;
    logic pending_write;
    logic [DATA_WIDTH-1:0] pending_write_data;
    logic [(DATA_WIDTH/8)-1:0] pending_write_be;
    logic [ADDR_WIDTH-1:0] miss_line_addr;
    logic [WAY_W-1:0] hit_way;
    logic [WAY_W-1:0] victim_way;
    logic [WAY_W-1:0] victim_way_reg;
    logic [WAY-1:0] hit_array;

    logic [IDX_W-1:0] CpuIdx;
    logic [TAG_W-1:0] CpuTag;
    logic [OFF_W-1:0] CpuOffset;
    logic [OFF_W-1:BYTE_OFF_W] CpuWordOffset;


    logic [IDX_W-1:0] CpuIdx_reg;
    logic [TAG_W-1:0] CpuTag_reg;
    logic [OFF_W-1:0] CpuOffset_reg;
    logic [OFF_W-1:BYTE_OFF_W] CpuWordOffset_reg;

    logic read_through_hit_reg;
    logic read_through_hit;
    logic refill_error_reg;
    logic refill_error;
    logic beat_error;
    logic bus_error;

    logic flush_pending, flush_requested, invalidate_pending, invalidate_requested;
    logic maintenance_active;
    logic flush_start, flush_advance, flush_last, flush_done, flushing;
    logic invalidate_done;

    logic [ADDR_WIDTH-1:0] MAWAddr_next;
    logic [7:0]            MAWLen_next;
    logic [2:0]            MAWSize_next;
    axi_burst_t            MAWBurst_next;
    logic                  MAWValid_next;
    logic [DATA_WIDTH-1:0] MWData_next;
    logic [(DATA_WIDTH/8)-1:0] MWStrb_next;
    logic                  MWLast_next;
    logic                  MWValid_next;

    logic                  MBReady_next;
    logic [ADDR_WIDTH-1:0] MARAddr_next;
    logic [7:0]            MARLen_next;
    logic [2:0]            MARSize_next;
    axi_burst_t            MARBurst_next;
    logic                  MARValid_next;

    logic [WAY_W-1:0] lru_way [SETS];


    axi_state_t state, next_state;

    // Derives the flush and invalidate requests, their start and completion strobes and the walk end.
    always_comb
    begin
        flush_requested = CPUFlushAll || flush_pending;
        invalidate_requested = CPUInvalidateAll || invalidate_pending;
        maintenance_active = flush_requested || invalidate_requested;
        flush_start = !READ_ONLY && (state == AXI_IDLE) && flush_requested;
        flush_last = (CpuIdx_reg == IDX_W'(SETS - 1)) &&
                     (victim_way_reg == WAY_W'(WAY - 1));
        flush_done = (READ_ONLY && (state == AXI_IDLE) && flush_requested) ||
                     (flush_advance && flush_last);
        invalidate_done = (state == AXI_IDLE) && !flush_requested && invalidate_requested;
    end

    // Holds pending flush and invalidate requests, the flushing flag and the one-cycle done pulses.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            flush_pending <= 1'b0;
            invalidate_pending <= 1'b0;
            flushing <= 1'b0;
            CPUFlushDone <= 1'b0;
            CPUInvalidateDone <= 1'b0;
        end
        else
        begin
            flush_pending <= flush_requested && !flush_done;
            invalidate_pending <= invalidate_requested && !invalidate_done;
            flushing <= (flushing || flush_start) && !flush_done;
            CPUFlushDone <= flush_done;
            CPUInvalidateDone <= invalidate_done;
        end
    end

    // Byte-wise merge of a store into a cached word.
    function automatic logic [DATA_WIDTH-1:0] MergeBytes(
        input logic [DATA_WIDTH-1:0]     OldWord,
        input logic [DATA_WIDTH-1:0]     NewWord,
        input logic [(DATA_WIDTH/8)-1:0] ByteEn
    );
        MergeBytes = OldWord;
        for(int b = 0; b < DATA_WIDTH/8; b++)
            if(ByteEn[b])
                MergeBytes[8*b +: 8] = NewWord[8*b +: 8];
    endfunction:MergeBytes

    // Splits the CPU address into byte offset, word offset, set index and tag.
    always_comb
    begin
        CpuOffset = CPUAddr[OFF_W-1:0];
        CpuWordOffset = CPUAddr[OFF_W-1:BYTE_OFF_W];
        if(WAY == TOTAL_LINES)
        begin
            CpuIdx = '0;
            CpuTag = CPUAddr[ADDR_WIDTH-1:OFF_W];
        end
        else
        begin
            CpuIdx = CPUAddr[OFF_W+IDX_W-1:OFF_W];
            CpuTag = CPUAddr[ADDR_WIDTH-1:OFF_W+IDX_W];
        end
    end


    // Extracts the word offset of the latched request address.
    always_comb
    begin
        CpuWordOffset_reg = CpuOffset_reg[OFF_W-1:BYTE_OFF_W];
    end

    // Compares the set tags to find the hit way and picks the victim: the first invalid way, else the LRU way.
    always_comb
    begin
        hit_array = '0;
        hit_way = '0;
        victim_way = lru_way[CpuIdx];

        for(int i = 0; i < WAY; i++)
        begin
            if(valid_reg[CpuIdx][i] && (tags_reg[CpuIdx][i] == CpuTag))
            begin
                hit_array[i] = 1'b1;
                hit_way |= WAY_W'(i);
            end
        end

        for(int i = WAY - 1; i >= 0; i--)
        begin
            if(!valid_reg[CpuIdx][i])
            begin
                victim_way = WAY_W'(i);
            end
        end
    end

    generate
        if(WAY == 1)
        begin : gen_direct_mapped
            // A single way is always the victim.
            always_comb
            begin
                foreach (lru_way[i])
                begin
                    lru_way[i] = '0;
                end
            end

            // Reports a hit for a matching valid line or a completed read-through, and idle requests count as hit.
            always_comb
            begin
                if(maintenance_active)
                begin
                    CacheHit = 1'b0;
                end
                else if(CPUReadEn || CPUWriteEn)
                begin
                    if((|hit_array) && (state == AXI_IDLE))
                    begin
                        CacheHit = 1'b1;
                    end
                    else if(read_through_hit_reg)
                    begin
                        CacheHit = 1'b1;
                    end
                    else
                    begin
                        CacheHit = 1'b0;
                    end
                end
                else
                begin
                    CacheHit = 1'b1;
                end
            end

            // Returns the read-through word or the hit line word, otherwise zero.
            always_comb
            begin
                if(read_through_hit_reg)
                begin
                    CPUReadData = rt_data_reg;
                end
                else if(hit_array[0] && CacheHit && (state == AXI_IDLE))
                begin
                    CPUReadData = rd_data;
                end
                else
                begin
                    CPUReadData = '0;
                end
            end
        end:gen_direct_mapped
        else
        begin:gen_set_associative
            // Reports a hit for a matching valid line or a completed read-through, and idle requests count as hit.
            always_comb
            begin
                if(maintenance_active)
                begin
                    CacheHit = 1'b0;
                end
                else if(CPUReadEn || CPUWriteEn)
                begin
                    if(|hit_array && (state == AXI_IDLE))
                    begin
                        CacheHit = 1'b1;
                    end
                    else if(read_through_hit_reg)
                    begin
                        CacheHit = 1'b1;
                    end
                    else
                    begin
                        CacheHit = 1'b0;
                    end
                end
                else
                begin
                    CacheHit = 1'b1;
                end
            end

            // Returns the hit line word or the read-through word, otherwise zero.
            always_comb
            begin
                if(hit_array[WAY-1] && CacheHit && (state == AXI_IDLE))
                begin
                    CPUReadData = rd_data;
                end
                else if(read_through_hit_reg)
                begin
                    CPUReadData = rt_data_reg;
                end
                else if((|hit_array) && CacheHit && (state == AXI_IDLE))
                begin
                    CPUReadData = rd_data;
                end
                else
                begin
                    CPUReadData = '0;
                end
            end

            logic [WAY_W-1:0] lru_age [SETS][WAY];
            logic             lru_touch;
            logic [IDX_W-1:0] lru_touch_idx;
            logic [WAY_W-1:0] lru_touch_way;

            // Selects the set and way that become most recently used on a refill completion or a hit.
            always_comb
            begin
                lru_touch = 1'b0;
                lru_touch_idx = CpuIdx;
                lru_touch_way = hit_way;
                if((state == AXI_RD_DATA) && MRRValid && MRReady && MRRLast &&
                   (MRRResp == AXI_OKAY) && !refill_error_reg)
                begin
                    lru_touch = 1'b1;
                    lru_touch_idx = CpuIdx_reg;
                    lru_touch_way = victim_way_reg;
                end
                else if((CPUReadEn || CPUWriteEn) && (|hit_array) &&
                        (state == AXI_IDLE) && !maintenance_active)
                begin
                    lru_touch = 1'b1;
                end
            end

            // Updates the LRU age ranks: the touched way becomes youngest and younger-aged ways age by one.
            always_ff @(posedge clk or negedge rst)
            begin
                if(!rst)
                begin
                    foreach (lru_age[i, j]) lru_age[i][j] <= WAY_W'(j);
                end
                else if(lru_touch)
                begin
                    for(int j = 0; j < WAY; j++)
                    begin
                        if(WAY_W'(j) == lru_touch_way)
                            lru_age[lru_touch_idx][j] <= '0;
                        else if(lru_age[lru_touch_idx][j] < lru_age[lru_touch_idx][lru_touch_way])
                            lru_age[lru_touch_idx][j] <= lru_age[lru_touch_idx][j] + 1'b1;
                    end
                end
            end

            // Selects the way with the oldest age rank as the LRU way of each set.
            always_comb
            begin
                foreach (lru_way[i])
                begin
                    lru_way[i] = '0;
                    for(int j = 0; j < WAY; j++)
                        if(lru_age[i][j] == WAY_W'(WAY-1))
                            lru_way[i] = WAY_W'(j);
                end
            end
        end:gen_set_associative
    endgenerate

    // Latches the CPU request on a miss and steps the flush set and way counters.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            CpuIdx_reg <= '0;
            CpuTag_reg <= '0;
            CpuOffset_reg <= '0;
            pending_write <= 1'b0;
            pending_write_data <= '0;
            pending_write_be <= '0;
            miss_line_addr <= '0;
            victim_way_reg <= '0;
        end
        else
        begin
            if(flush_start)
            begin
                CpuIdx_reg <= '0;
                victim_way_reg <= '0;
            end
            else if(flush_advance && !flush_last)
            begin
                if(victim_way_reg == WAY_W'(WAY - 1))
                begin
                    CpuIdx_reg <= CpuIdx_reg + 1'b1;
                    victim_way_reg <= '0;
                end
                else
                begin
                    victim_way_reg <= victim_way_reg + 1'b1;
                end
            end
            else if((state == AXI_IDLE) && !maintenance_active &&
                    (CPUReadEn || CPUWriteEn) && !CacheHit)
            begin
                CpuOffset_reg <= CpuOffset;
                pending_write <= CPUWriteEn;
                pending_write_data <= CPUWriteData;
                pending_write_be <= CPUByteEn;
                miss_line_addr <= {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                victim_way_reg <= victim_way;
                CpuTag_reg <= CpuTag;
                if(WAY == TOTAL_LINES)
                begin
                    CpuIdx_reg <= '0;
                end
                else
                begin
                    CpuIdx_reg <= CpuIdx;
                end
            end
        end
    end

    // Registers the FSM state and the valid bits.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            state <= AXI_IDLE;
            foreach (valid_reg[i, j]) valid_reg[i][j] <= 1'b0;
        end
        else
        begin
            state <= next_state;
            foreach (valid_reg[i, j]) valid_reg[i][j] <= !invalidate_done && valid[i][j];
        end
    end

    // Tag and data storage have no reset because valid_reg qualifies every line.
    always_comb
    begin
        if(WAY == 1)
            fill_way = '0;
        else
            fill_way = victim_way_reg;
        if(state == AXI_IDLE)
        begin
            rd_idx  = CpuIdx;
            rd_way  = hit_way;
            rd_word = CpuWordOffset;
        end
        else
        begin
            rd_idx  = CpuIdx_reg;
            rd_way  = fill_way;
            if(state == AXI_WR_ADDR)
                rd_word = '0;
            else
                rd_word = WORD_W'(counter_reg + 1'b1);
        end
        rd_data = data_reg[rd_idx][rd_way][rd_word];
    end

    // Writes the data bytes, the tag and the read-through word into storage.
    always_ff @(posedge clk)
    begin
        if(data_we)
            for(int b = 0; b < DATA_BYTES; b++)
                if(data_be[b])
                    data_reg[data_idx][data_way][data_word][8*b +: 8] <= data_wdata[8*b +: 8];
        if(tag_we)
            tags_reg[CpuIdx_reg][fill_way] <= CpuTag_reg;
        if(read_through_hit)
            rt_data_reg <= MRRData;
    end

    // Flags a refill beat with an error response and reports a bus error when the requested word fails, or when the line of a pending store fails.
    always_comb
    begin
        beat_error = (state == AXI_RD_DATA) && MRRValid && MRReady && (MRRResp != AXI_OKAY);
        if(pending_write)
        begin
            bus_error = (state == AXI_RD_DATA) && MRRValid && MRReady && MRRLast && (beat_error || refill_error_reg);
        end
        else
        begin
            bus_error = beat_error && (counter_reg == CpuWordOffset_reg);
        end
    end

    // Registers the AXI master channels, the beat counter and the refill status, and keeps a read-through word while the CPU holds it.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            MAWAddr <= '0;
            MAWLen <= '0;
            MAWSize <= '0;
            MAWBurst <= FIXED;
            MAWValid <= 1'b0;
            MWData <= '0;
            MWStrb <= '0;
            MWLast <= 1'b0;
            MWValid <= 1'b0;
            MBReady <= 1'b0;
            MARAddr <= '0;
            MARLen <= '0;
            MARSize <= '0;
            MARBurst <= FIXED;
            MARValid <= 1'b0;
            MRReady <= 1'b0;
            counter_reg <= '0;
            read_through_hit_reg <= 1'b0;
            refill_error_reg <= 1'b0;
            CPUBusError <= 1'b0;
        end
        else
        begin
            MAWAddr <= MAWAddr_next;
            MAWLen <= MAWLen_next;
            MAWSize <= MAWSize_next;
            MAWBurst <= MAWBurst_next;
            MAWValid <= MAWValid_next;
            MWData <= MWData_next;
            MWStrb <= MWStrb_next;
            MWLast <= MWLast_next;
            MWValid <= MWValid_next;
            MBReady <= MBReady_next;
            MARAddr <= MARAddr_next;
            MARLen <= MARLen_next;
            MARSize <= MARSize_next;
            MARBurst <= MARBurst_next;
            MARValid <= MARValid_next;
            MRReady <= 1'b1;
            counter_reg <= counter;
            read_through_hit_reg <= read_through_hit || (read_through_hit_reg && CPUHold);
            refill_error_reg <= refill_error;
            CPUBusError <= bus_error;
        end
    end

    generate
        if(READ_ONLY)
        begin:gen_read_only_cache
            for(genvar s = 0; s < SETS; s++) begin : gen_clean_set
                for(genvar w = 0; w < WAY; w++) begin : gen_clean_way
                    // Ties the dirty bit of a read-only cache to zero.
                    always_comb
                    begin
                        dirty_reg[s][w] = 1'b0;
                    end
                end
            end
            // Ties flush_advance low because a read-only cache has no write-back walk.
            always_comb
            begin
                flush_advance = 1'b0;
            end

            // Computes the next state and AXI channel values of the read-only cache.
            always_comb
            begin
                next_state = state;
                valid = valid_reg;
                data_we = 1'b0;
                data_idx = CpuIdx_reg;
                data_way = fill_way;
                data_word = counter_reg;
                data_wdata = MRRData;
                data_be = '1;
                tag_we = 1'b0;
                MAWAddr_next = MAWAddr;
                MAWLen_next = MAWLen;
                MAWSize_next = MAWSize;
                MAWBurst_next = MAWBurst;
                MAWValid_next = MAWValid;
                MWData_next = MWData;
                MWStrb_next = MWStrb;
                MWLast_next = MWLast;
                MWValid_next = MWValid;
                MBReady_next = MBReady;
                MARAddr_next = MARAddr;
                MARLen_next = MARLen;
                MARSize_next = MARSize;
                MARBurst_next = MARBurst;
                MARValid_next = MARValid;
                counter = counter_reg;
                read_through_hit = 1'b0;
                refill_error = refill_error_reg;

                // Steps the read-only refill FSM through idle, read address and read data.
                case(state)
                    AXI_IDLE:
                    begin
                        if(CPUReadEn && !CacheHit && !maintenance_active)
                        begin
                            next_state = AXI_RD_ADDR;
                            MARValid_next = 1'b1;
                            MARAddr_next = {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                            MARLen_next = LINE_WORDS - 1;
                            MARSize_next = TRANSFER_SIZE;
                            MARBurst_next = INCR;
                            counter = '0;
                            read_through_hit = 1'b0;
                            refill_error = 1'b0;
                            MAWAddr_next = 'b0;
                            MAWLen_next = 'b0;
                            MAWSize_next = 'b0;
                            MAWBurst_next = FIXED;
                            MAWValid_next = 'b0;
                            MWData_next = 'b0;
                            MWStrb_next = 'b0;
                            MWLast_next = 'b0;
                            MWValid_next = 'b0;
                            MBReady_next = 'b0;
                        end
                        else
                        begin
                            next_state = AXI_IDLE;
                            MAWValid_next = 1'b0;
                            MARAddr_next = '0;
                            MARValid_next = 1'b0;
                            MARLen_next = '0;
                            MARSize_next = '0;
                            MARBurst_next = INCR;
                            counter = '0;
                            read_through_hit = 1'b0;
                            refill_error = 1'b0;
                            MAWAddr_next = 'b0;
                            MAWLen_next = 'b0;
                            MAWSize_next = 'b0;
                            MAWBurst_next = FIXED;
                            MAWValid_next = 'b0;
                            MWData_next = 'b0;
                            MWStrb_next = 'b0;
                            MWLast_next = 'b0;
                            MWValid_next = 'b0;
                            MBReady_next = 'b0;
                        end
                    end
                    AXI_RD_ADDR:
                    begin
                        if(MARReady && MARValid)
                        begin
                            next_state = AXI_RD_DATA;
                            MARValid_next = 1'b0;
                            MAWValid_next = 1'b0;
                            MARAddr_next = '0;
                            MARValid_next = 1'b0;
                            MARLen_next = '0;
                            MARSize_next = '0;
                            MARBurst_next = INCR;
                            counter = '0;
                            read_through_hit = 1'b0;
                        end
                    end

                    AXI_RD_DATA:
                    begin
                        if(WAY == 1)
                        begin:direct_mapped_read
                            if(MRRValid && MRReady)
                            begin
                                if(MRRResp == AXI_OKAY)
                                begin
                                    data_we = 1'b1;
                                end
                                else
                                begin
                                    refill_error = 1'b1;
                                end
                                if((MRRResp == AXI_OKAY) && (counter == (CpuWordOffset_reg)))
                                begin
                                    read_through_hit = 1'b1;
                                end
                                else
                                begin
                                    read_through_hit = 1'b0;
                                end
                                counter = counter + 1'b1;
                                if(MRRLast)
                                begin
                                    if((MRRResp == AXI_OKAY) && !refill_error_reg)
                                    begin
                                        valid[CpuIdx_reg][0] = 1'b1;
                                        tag_we = 1'b1;
                                    end
                                    next_state = AXI_IDLE;
                                    counter = '0;
                                end
                            end
                        end:direct_mapped_read
                        else
                        begin:set_associative_read
                            if(MRRValid && MRReady)
                            begin
                                if(MRRResp == AXI_OKAY)
                                begin
                                    data_we = 1'b1;
                                end
                                else
                                begin
                                    refill_error = 1'b1;
                                end
                                if((MRRResp == AXI_OKAY) && (counter == (CpuWordOffset_reg)))
                                begin
                                    read_through_hit = 1'b1;
                                end
                                else
                                begin
                                    read_through_hit = 1'b0;
                                end
                                counter = counter + 1'b1;

                                if(MRRLast)
                                begin
                                    if((MRRResp == AXI_OKAY) && !refill_error_reg)
                                    begin
                                        valid[CpuIdx_reg][victim_way_reg] = 1'b1;
                                        tag_we = 1'b1;
                                    end
                                    next_state = AXI_IDLE;
                                    MAWValid_next = 1'b0;
                                    MARAddr_next = '0;
                                    MARValid_next = 1'b0;
                                    MARLen_next = '0;
                                    MARSize_next = '0;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                end
                            end
                        end:set_associative_read
                    end
                endcase
                if(beat_error)
                    valid[CpuIdx_reg][fill_way] = 1'b0;
            end
        end:gen_read_only_cache

        else
        begin:gen_read_write_cache

            logic dirty [SETS][WAY];

            // Registers the per-line dirty bits.
            always_ff @(posedge clk or negedge rst)
            begin
                if(!rst)
                begin
                    foreach (dirty_reg[i, j]) dirty_reg[i][j] <= 1'b0;
                end
                else
                begin
                    foreach (dirty_reg[i, j]) dirty_reg[i][j] <= dirty[i][j];
                end
            end

            // Computes the next state and AXI channel values of the write-back cache.
            always_comb
            begin
                next_state = state;
                valid = valid_reg;
                data_we = 1'b0;
                data_idx = CpuIdx_reg;
                data_way = fill_way;
                data_word = counter_reg;
                data_wdata = MRRData;
                data_be = '1;
                tag_we = 1'b0;
                MAWAddr_next = MAWAddr;
                MAWLen_next = MAWLen;
                MAWSize_next = MAWSize;
                MAWBurst_next = MAWBurst;
                MAWValid_next = MAWValid;
                MWData_next = MWData;
                MWStrb_next = MWStrb;
                MWLast_next = MWLast;
                MWValid_next = MWValid;
                MBReady_next = MBReady;
                MARAddr_next = MARAddr;
                MARLen_next = MARLen;
                MARSize_next = MARSize;
                MARBurst_next = MARBurst;
                MARValid_next = MARValid;
                counter = counter_reg;
                read_through_hit = 1'b0;
                refill_error = refill_error_reg;
                dirty = dirty_reg;
                flush_advance = 1'b0;

                // Steps the write-back FSM through idle, refill, flush and write-back transfers.
                case(state)
                    AXI_IDLE:
                    begin
                        read_through_hit = 1'b0;
                        if(flush_start)
                        begin
                            next_state = AXI_FLUSH;
                        end
                        else if(invalidate_done)
                        begin
                            foreach(dirty[i, j]) dirty[i][j] = 1'b0;
                        end
                        else if(CPUReadEn && !CacheHit)
                        begin
                            if(WAY == 1)
                            begin:direct_mapped_read
                                if (valid_reg[CpuIdx][0] && dirty_reg[CpuIdx][0])
                                begin
                                    next_state = AXI_WR_ADDR;
                                    MAWValid_next = 1'b1;
                                    MAWAddr_next = {tags_reg[CpuIdx][0], CpuIdx, {OFF_W{1'b0}}};
                                    MAWLen_next = LINE_WORDS - 1;
                                    MAWSize_next = TRANSFER_SIZE;
                                    MAWBurst_next = INCR;
                                    counter = '0;
                                    MBReady_next = 1'b0;
                                    refill_error = 1'b0;
                                end
                                else
                                begin
                                    MARValid_next = 1'b1;
                                    MARAddr_next = {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                                    MARLen_next = LINE_WORDS - 1;
                                    MARSize_next = TRANSFER_SIZE;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                    refill_error = 1'b0;
                                    next_state = AXI_RD_ADDR;

                                end
                            end:direct_mapped_read
                            else
                            begin:set_associative_read
                                if (valid_reg[CpuIdx][victim_way] && dirty_reg[CpuIdx][victim_way])
                                begin
                                    next_state = AXI_WR_ADDR;
                                    MAWValid_next = 1'b1;
                                    if(WAY == TOTAL_LINES)
                                        MAWAddr_next = ADDR_WIDTH'({tags_reg[CpuIdx][victim_way], {OFF_W{1'b0}}});
                                    else
                                        MAWAddr_next = {tags_reg[CpuIdx][victim_way], CpuIdx, {OFF_W{1'b0}}};
                                    MAWLen_next = LINE_WORDS - 1;
                                    MAWSize_next = TRANSFER_SIZE;
                                    MAWBurst_next = INCR;
                                    counter = '0;
                                    MBReady_next = 1'b0;
                                    refill_error = 1'b0;
                                end
                                else
                                begin
                                    MARValid_next = 1'b1;
                                    MARAddr_next = {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                                    MARLen_next = LINE_WORDS - 1;
                                    MARSize_next = TRANSFER_SIZE;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                    refill_error = 1'b0;
                                    next_state = AXI_RD_ADDR;
                                end
                            end:set_associative_read
                        end
                        else if(CPUWriteEn && CacheHit)
                        begin
                            next_state = AXI_IDLE;
                            MAWValid_next = 1'b0;
                            MARAddr_next = '0;
                            MARValid_next = 1'b0;
                            MARLen_next = '0;
                            MARSize_next = '0;
                            MARBurst_next = INCR;

                            MAWAddr_next = 'b0;
                            MAWLen_next = 'b0;
                            MAWSize_next = 'b0;
                            MAWBurst_next = FIXED;
                            MAWValid_next = 'b0;
                            MWData_next = 'b0;
                            MWStrb_next = 'b0;
                            MWLast_next = 'b0;
                            MWValid_next = 'b0;

                            counter = '0;
                            read_through_hit = 1'b0;
                            if(WAY == 1)
                            begin:direct_mapped_write
                                data_we = 1'b1;
                                data_idx = CpuIdx;
                                data_way = '0;
                                data_word = CpuWordOffset;
                                data_wdata = CPUWriteData;
                                data_be = CPUByteEn;
                                dirty[CpuIdx][0] = 1'b1;
                            end:direct_mapped_write
                            else
                            begin:set_associative_write
                                data_we = 1'b1;
                                data_idx = CpuIdx;
                                data_way = hit_way;
                                data_word = CpuWordOffset;
                                data_wdata = CPUWriteData;
                                data_be = CPUByteEn;
                                dirty[CpuIdx][hit_way] = 1'b1;
                            end:set_associative_write
                        end
                        else if(CPUWriteEn && !CacheHit)
                        begin
                            if(WAY == 1)
                            begin:direct_mapped_write_miss
                                if(valid_reg[CpuIdx][0] && dirty_reg[CpuIdx][0])
                                begin
                                    next_state = AXI_WR_ADDR;
                                    MAWValid_next = 1'b1;
                                    MAWAddr_next = {tags_reg[CpuIdx][0], CpuIdx, {OFF_W{1'b0}}};
                                    MAWLen_next = LINE_WORDS - 1;
                                    MAWSize_next = TRANSFER_SIZE;
                                    MAWBurst_next = INCR;
                                    counter = '0;
                                    MBReady_next = 1'b0;
                                end
                                else
                                begin
                                    MARValid_next = 1'b1;
                                    MARAddr_next = {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                                    MARLen_next = LINE_WORDS - 1;
                                    MARSize_next = TRANSFER_SIZE;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                    read_through_hit = 1'b0;
                                    refill_error = 1'b0;
                                    next_state = AXI_RD_ADDR;
                                end
                            end:direct_mapped_write_miss
                            else
                            begin:set_associative_write_miss
                                if(valid_reg[CpuIdx][victim_way] && dirty_reg[CpuIdx][victim_way])
                                begin
                                    next_state = AXI_WR_ADDR;
                                    MAWValid_next = 1'b1;
                                    if(WAY == TOTAL_LINES)
                                        MAWAddr_next = ADDR_WIDTH'({tags_reg[CpuIdx][victim_way], {OFF_W{1'b0}}});
                                    else
                                        MAWAddr_next = {tags_reg[CpuIdx][victim_way], CpuIdx, {OFF_W{1'b0}}};
                                    MAWLen_next = LINE_WORDS - 1;
                                    MAWSize_next = TRANSFER_SIZE;
                                    MAWBurst_next = INCR;
                                    counter = '0;
                                    MBReady_next = 1'b0;
                                end
                                else
                                begin
                                    MARValid_next = 1'b1;
                                    MARAddr_next = {CPUAddr[ADDR_WIDTH-1:OFF_W], {OFF_W{1'b0}}};
                                    MARLen_next = LINE_WORDS - 1;
                                    MARSize_next = TRANSFER_SIZE;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                    read_through_hit = 1'b0;
                                    refill_error = 1'b0;
                                    next_state = AXI_RD_ADDR;
                                end
                            end:set_associative_write_miss
                        end
                    end

                    AXI_FLUSH:
                    begin
                        if(valid_reg[CpuIdx_reg][fill_way] && dirty_reg[CpuIdx_reg][fill_way])
                        begin
                            next_state = AXI_WR_ADDR;
                            MAWValid_next = 1'b1;
                            MAWAddr_next =
                                (ADDR_WIDTH'(tags_reg[CpuIdx_reg][fill_way]) << (IDX_W_RAW + OFF_W)) |
                                (ADDR_WIDTH'(CpuIdx_reg) << OFF_W);
                            MAWLen_next = 8'(LINE_WORDS - 1);
                            MAWSize_next = 3'(TRANSFER_SIZE);
                            MAWBurst_next = INCR;
                            counter = '0;
                        end
                        else
                        begin
                            flush_advance = 1'b1;
                        end
                    end

                    AXI_WR_ADDR:
                    begin
                        if(MAWValid && MAWReady)
                        begin
                            next_state = AXI_WR_DATA;
                            MAWValid_next = 1'b0;
                            MWStrb_next = {(DATA_BYTES){1'b1}};
                            MWValid_next = 1'b1;
                            MWLast_next = (LINE_WORDS == 1);
                            MARAddr_next = '0;
                            MARValid_next = 1'b0;
                            MARLen_next = '0;
                            MARSize_next = '0;
                            MARBurst_next = INCR;
                            MWData_next = rd_data;
                        end
                    end

                    AXI_WR_DATA:
                    begin
                        if(MWValid && MWReady)
                        begin
                            if(counter_reg == (LINE_WORDS - 1))
                            begin
                                next_state = AXI_WR_RESP;
                                MWValid_next = 1'b0;
                                MWLast_next = 1'b0;
                                MBReady_next = 1'b1;
                                counter = '0;
                            end
                            else
                            begin
                                counter = counter_reg + 1'b1;
                                MWStrb_next = {(DATA_BYTES){1'b1}};
                                MWValid_next = 1'b1;
                                MWLast_next = ((counter_reg + 1'b1) == (LINE_WORDS - 1));
                                MWData_next = rd_data;
                            end
                        end
                    end

                    AXI_WR_RESP:
                    begin
                        MBReady_next = 1'b1;
                        if(MBValid && MBReady)
                        begin
                            MBReady_next = 1'b0;
                            MAWValid_next = 1'b0;
                            if(flushing)
                            begin
                                next_state = AXI_FLUSH;
                                dirty[CpuIdx_reg][fill_way] = 1'b0;
                                flush_advance = 1'b1;
                            end
                            else
                            begin
                                next_state = AXI_RD_ADDR;
                                MARValid_next = 1'b1;
                                MARAddr_next = miss_line_addr;
                                MARLen_next = LINE_WORDS - 1;
                                MARSize_next = TRANSFER_SIZE;
                                MARBurst_next = INCR;
                                counter = '0;
                                read_through_hit = 1'b0;
                                refill_error = 1'b0;
                                if(WAY == 1)
                                begin
                                    dirty[CpuIdx_reg][0] = 1'b0;
                                end
                                else
                                begin
                                    dirty[CpuIdx_reg][victim_way_reg] = 1'b0;
                                end

                            end
                        end
                    end

                    AXI_RD_ADDR:
                    begin
                        if(MARReady && MARValid)
                        begin
                            next_state = AXI_RD_DATA;
                            MARValid_next = 1'b0;
                            MAWValid_next = 1'b0;
                            MARAddr_next = '0;
                            MARValid_next = 1'b0;
                            MARLen_next = '0;
                            MARSize_next = '0;
                            MARBurst_next = INCR;
                            counter = '0;
                            read_through_hit = 1'b0;
                            refill_error = 1'b0;
                        end
                    end

                    AXI_RD_DATA:
                    begin
                        if(WAY == 1)
                        begin:direct_mapped_read_loop
                            if(MRRValid && MRReady)
                            begin
                                if(MRRResp == AXI_OKAY)
                                begin
                                    data_we = 1'b1;
                                    if(pending_write && (counter == CpuWordOffset_reg))
                                        data_wdata = MergeBytes(MRRData, pending_write_data, pending_write_be);
                                end
                                else
                                begin
                                    refill_error = 1'b1;
                                end
                                if((MRRResp == AXI_OKAY) && !pending_write &&
                                   (counter == (CpuWordOffset_reg)))
                                begin
                                    read_through_hit = 1'b1;
                                end
                                else
                                begin
                                    read_through_hit = 1'b0;
                                end
                                counter = counter + 1'b1;
                                if(MRRLast)
                                begin
                                    if((MRRResp == AXI_OKAY) && !refill_error_reg)
                                    begin
                                        if(pending_write)
                                        begin
                                            dirty[CpuIdx_reg][0] = 1'b1;
                                        end
                                        else
                                        begin
                                            dirty[CpuIdx_reg][0] = 1'b0;
                                        end
                                        valid[CpuIdx_reg][0] = 1'b1;
                                        tag_we = 1'b1;
                                    end
                                    next_state = AXI_IDLE;
                                    counter = '0;
                                end
                            end
                        end:direct_mapped_read_loop
                        else
                        begin:set_associative_read_loop
                            if(MRRValid && MRReady)
                            begin
                                if(MRRResp == AXI_OKAY)
                                begin
                                    data_we = 1'b1;
                                    if(pending_write && (counter == CpuWordOffset_reg))
                                        data_wdata = MergeBytes(MRRData, pending_write_data, pending_write_be);
                                end
                                else
                                begin
                                    refill_error = 1'b1;
                                end
                                if((MRRResp == AXI_OKAY) && !pending_write &&
                                   (counter == (CpuWordOffset_reg)))
                                begin
                                    read_through_hit = 1'b1;
                                end
                                else
                                begin
                                    read_through_hit = 1'b0;
                                end
                                counter = counter + 1'b1;

                                if(MRRLast)
                                begin
                                    if((MRRResp == AXI_OKAY) && !refill_error_reg)
                                    begin
                                        if(pending_write)
                                        begin
                                            dirty[CpuIdx_reg][victim_way_reg] = 1'b1;
                                        end
                                        else
                                        begin
                                            dirty[CpuIdx_reg][victim_way_reg] = 1'b0;
                                        end
                                        valid[CpuIdx_reg][victim_way_reg] = 1'b1;
                                        tag_we = 1'b1;
                                    end
                                    next_state = AXI_IDLE;
                                    MAWValid_next = 1'b0;
                                    MARAddr_next = '0;
                                    MARValid_next = 1'b0;
                                    MARLen_next = '0;
                                    MARSize_next = '0;
                                    MARBurst_next = INCR;
                                    counter = '0;
                                end
                            end
                        end:set_associative_read_loop
                    end
                endcase
                if(beat_error)
                    valid[CpuIdx_reg][fill_way] = 1'b0;
                if(flush_advance && flush_last)
                    next_state = AXI_IDLE;
            end
        end:gen_read_write_cache
    endgenerate
endmodule
