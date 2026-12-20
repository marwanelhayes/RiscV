import uvm_pkg::*;
import shared_pkg::*;
// Used by cache via bind in mem_top, risc_top and fetch_top.
module cache_sva #(
    parameter int DATA_WIDTH  = 32,
    parameter int ADDR_WIDTH  = 32,
    parameter int TOTAL_LINES = 32,
    parameter int WAY         = 4,
    parameter int LINE_WORDS  = 4,
    parameter int SETS  = TOTAL_LINES / WAY,
    parameter int OFF_W = $clog2(LINE_WORDS * (DATA_WIDTH/8)),
    parameter int IDX_W = (SETS > 1) ? $clog2(SETS) : 1,
    parameter int WAY_W = (WAY  > 1) ? $clog2(WAY)  : 1,
    parameter int TAG_W = ADDR_WIDTH - OFF_W - ((SETS > 1) ? $clog2(SETS) : 0)
)
(
    input logic                 clk,
    input logic                 rst,
    input logic                 CPUReadEn,
    input logic                 CPUWriteEn,
    input logic                 CPUFlushDone,
    input logic                 CPUInvalidateDone,
    input logic                 maintenance_active,
    input logic                 CacheHit,
    input logic [WAY-1:0]       hit_array,
    input wire logic            valid_reg [SETS][WAY],
    input wire logic            dirty_reg [SETS][WAY],
    input wire logic [TAG_W-1:0] tags_reg [SETS][WAY],
    input logic [IDX_W-1:0]     CpuIdx,
    input logic [TAG_W-1:0]     CpuTag,
    input logic [WAY_W-1:0]     victim_way,
    input wire logic [WAY_W-1:0] lru_way [SETS],
    input axi_state_t           state,
    input logic [DATA_WIDTH-1:0] CPUReadData,
    input logic [ADDR_WIDTH-1:0] MARAddr,
    input logic                 MARValid,
    input logic [DATA_WIDTH-1:0] MRRData,
    input logic                 MRRValid,
    input logic                 MRReady,
    input logic                 MRRLast,
    input logic                 read_through_hit,
    input logic                 read_through_hit_reg,
    input logic                 MBValid,
    input logic                 MBReady,
    input axi_resp_t            MBResp,
    input logic [IDX_W-1:0]     CpuIdx_reg,
    input logic [WAY_W-1:0]     fill_way,
    input logic                 flushing
);

    // Returns whether a set has at least one invalid way.
    function automatic bit any_invalid(int idx);
        any_invalid = 1'b0;
        for(int i = 0; i < WAY; i++)
            if(!valid_reg[idx][i])
                any_invalid = 1'b1;
    endfunction

    // Defines the property that at most one way claims a hit on a read or write.
    property p_hit_onehot;
        @(posedge clk) disable iff(!rst)
            (CPUReadEn || CPUWriteEn) |-> ($countones(hit_array) <= 1);
    endproperty
    // Checks that at most one way claims a hit on a read or write.
    a_hit_onehot: assert property(p_hit_onehot)
        else uvm_report_error("SVA_CACHE", $sformatf("hit_array not one-hot (%b) - aliasing tags", hit_array));
    // Covers an access where the one-hot hit property holds.
    a_hit_onehot_cover: cover property (p_hit_onehot);

    // Defines the duplicate-tag check that runs on every clock during reset.
    always @(posedge clk)
        if(rst)
            for(int s = 0; s < SETS; s++)
                for(int i = 0; i < WAY; i++)
                    for(int j = i + 1; j < WAY; j++)
                        // Checks that no two valid ways in a set hold the same tag.
                        assert(!(valid_reg[s][i] && valid_reg[s][j] &&
                                 (tags_reg[s][i] == tags_reg[s][j])))
                        else uvm_report_error("SVA_CACHE", $sformatf("duplicate valid tag in set %0d (ways %0d,%0d)", s, i, j));

    // Defines the property that CacheHit matches the hit array on an idle access.
    property p_idle_hit_matches_tags;
        @(posedge clk) disable iff(!rst)
            ((CPUReadEn || CPUWriteEn) && (state == AXI_IDLE) && !maintenance_active) |->
                (CacheHit == (|hit_array));
    endproperty
    // Checks that an idle access reports CacheHit exactly when a way hits.
    a_idle_hit_matches_tags: assert property(p_idle_hit_matches_tags)
        else uvm_report_error("SVA_CACHE", "CacheHit does not match hit_array");
    // Covers an idle access where the hit property holds.
    a_idle_hit_matches_tags_cover: cover property (p_idle_hit_matches_tags);

    generate
        if(WAY > 1)
        begin : gen_repl_checks
            int unsigned ref_age   [SETS][WAY];
            logic        prev_valid [SETS][WAY];
            logic [TAG_W-1:0] prev_tag [SETS][WAY];

            // Marks a way as most recently used by zeroing its age and aging the younger ways.
            function automatic void ref_touch(int s, int w);
                for(int j = 0; j < WAY; j++)
                    if((j != w) && (ref_age[s][j] < ref_age[s][w]))
                        ref_age[s][j]++;
                ref_age[s][w] = 0;
            endfunction

            // Covers a set holding two valid lines, so the duplicate-tag check is exercised during reset.
            always @(posedge clk)
                if(rst)
                    // Covers a set with two valid lines during reset.
                    a_no_dup_tag_cover: cover(valid_reg[CpuIdx][0] && valid_reg[CpuIdx][1]);

            // Returns the way with the largest reference age, which is the true LRU way.
            function automatic int ref_lru(int s);
                ref_lru = 0;
                for(int j = 1; j < WAY; j++)
                    if(ref_age[s][j] > ref_age[s][ref_lru])
                        ref_lru = j;
            endfunction

            // Updates the reference ages and previous state each clock, and checks the victim choice on a miss.
            always @(posedge clk)
            begin
                if(!rst)
                begin
                    foreach(ref_age[s, w]) ref_age[s][w] = w;
                    foreach(prev_valid[s, w])
                    begin
                        prev_valid[s][w] = 1'b0;
                        prev_tag[s][w] = '0;
                    end
                end
                else
                begin
                    foreach(valid_reg[s, w])
                        if(valid_reg[s][w] && (!prev_valid[s][w] || (tags_reg[s][w] != prev_tag[s][w])))
                            ref_touch(s, w);

                    if((state == AXI_IDLE) && (CPUReadEn || CPUWriteEn) && !(|hit_array))
                    begin
                        if(any_invalid(CpuIdx))
                        begin
                            // Checks that the replacement victim is an invalid way when one exists in the set.
                            a_victim_invalid: assert(!valid_reg[CpuIdx][victim_way])
                                else uvm_report_error("SVA_CACHE", $sformatf("victim way %0d valid while an invalid way exists (set %0d)",
                                            victim_way, CpuIdx));
                            // Covers a replacement that picks an invalid way.
                            a_victim_invalid_cover: cover(!valid_reg[CpuIdx][victim_way]);
                        end
                        else
                        begin
                            // Checks that the replacement victim is the true LRU way when all ways are valid.
                            a_victim_lru: assert(victim_way == ref_lru(CpuIdx))
                                else uvm_report_error("SVA_CACHE", $sformatf("all ways valid but victim %0d != true-LRU way %0d (set %0d)",
                                            victim_way, ref_lru(CpuIdx), CpuIdx));
                            // Covers a replacement that picks the true LRU way.
                            a_victim_lru_cover: cover(victim_way == ref_lru(CpuIdx));
                        end
                    end

                    if((state == AXI_IDLE) && !maintenance_active &&
                       (CPUReadEn || CPUWriteEn) && (|hit_array))
                        for(int w = 0; w < WAY; w++)
                            if(hit_array[w])
                                ref_touch(CpuIdx, w);

                    foreach(valid_reg[s, w])
                    begin
                        prev_valid[s][w] = valid_reg[s][w];
                        prev_tag[s][w] = tags_reg[s][w];
                    end
                end
            end
        end
    endgenerate

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    // Checks that a miss on an idle cache starts a refill on the next cycle.
    a_miss_starts: assert property ((state == AXI_IDLE) && !maintenance_active &&
                                  (CPUReadEn || CPUWriteEn) && !CacheHit |=> state != AXI_IDLE)
        else uvm_report_error("SVA_CACHE", "miss did not start a refill the next cycle");
    // Covers a miss that starts a refill.
    a_miss_starts_cover: cover property ((state == AXI_IDLE) && !maintenance_active &&
                                       (CPUReadEn || CPUWriteEn) && !CacheHit |=> state != AXI_IDLE);
    // Checks that a hit while the FSM is busy is reported only as a read-through hit.
    a_busy_hit_is_rt: assert property ((CPUReadEn || CPUWriteEn) && CacheHit && (state != AXI_IDLE) |-> read_through_hit_reg)
        else uvm_report_error("SVA_CACHE", "hit reported while busy outside the read-through pulse");
    // Covers a busy-state hit that is a read-through hit.
    a_busy_hit_is_rt_cover: cover property ((CPUReadEn || CPUWriteEn) && CacheHit && (state != AXI_IDLE) |-> read_through_hit_reg);
    // Checks that the read-through hit pulse lasts one cycle.
    a_rt_pulse: assert property (read_through_hit_reg |=> !read_through_hit_reg)
        else uvm_report_error("SVA_CACHE", "read-through hit longer than one cycle");
    // Covers a read-through pulse that ends after one cycle.
    a_rt_pulse_cover: cover property (read_through_hit_reg |=> !read_through_hit_reg);
    // Checks that a read-through hit returns the arriving beat on the next cycle.
    a_rt_data: assert property (read_through_hit && CPUReadEn && !CPUWriteEn |=> read_through_hit_reg && CPUReadData == $past(MRRData))
        else uvm_report_error("SVA_CACHE", "read-through did not return the arriving beat the next cycle");
    // Covers a read-through hit that returns data.
    a_rt_data_cover: cover property (read_through_hit && CPUReadEn && !CPUWriteEn |=> read_through_hit_reg && CPUReadData == $past(MRRData));
    // Checks that the last refill beat returns the FSM to idle.
    a_refill_ends: assert property ((state == AXI_RD_DATA) && MRRValid && MRReady && MRRLast |=> state == AXI_IDLE)
        else uvm_report_error("SVA_CACHE", "last refill beat did not return the FSM to IDLE");
    // Covers a refill that ends on its last beat.
    a_refill_ends_cover: cover property ((state == AXI_RD_DATA) && MRRValid && MRReady && MRRLast |=> state == AXI_IDLE);
    // Checks that every refill burst starts on a line-aligned address.
    a_line_aligned: assert property ($rose(MARValid) |-> MARAddr[OFF_W-1:0] == '0)
        else uvm_report_error("SVA_CACHE", "refill burst address not line aligned");
    // Covers a refill burst start with a line-aligned address.
    a_line_aligned_cover: cover property ($rose(MARValid) |-> MARAddr[OFF_W-1:0] == '0);
    // Checks that the FSM state and CacheHit carry no X or Z.
    a_known: assert property (!$isunknown({state, CacheHit}))
        else uvm_report_error("SVA_CACHE", "X on state/CacheHit");
    // Covers a cycle with known FSM state and CacheHit.
    a_known_cover: cover property (!$isunknown({state, CacheHit}));

    // Checks that no hit is reported during maintenance.
    a_maintenance_stalls: assert property (maintenance_active |-> !CacheHit)
        else uvm_report_error("SVA_CACHE", "cache hit reported during maintenance");

    // Checks on reset that no line is dirty after a flush and no line is valid after an invalidate.
    always @(posedge clk)
        if(rst)
            foreach(valid_reg[s, w])
            begin
                if(CPUFlushDone)
                    // Checks that no line is dirty after a flush.
                    a_flush_cleans: assert(!(valid_reg[s][w] && dirty_reg[s][w]))
                        else uvm_report_error("SVA_CACHE", $sformatf("dirty line after flush (set %0d, way %0d)", s, w));
                if(CPUInvalidateDone)
                    // Checks that no line is valid after an invalidate.
                    a_invalidate_clears: assert(!valid_reg[s][w])
                        else uvm_report_error("SVA_CACHE", $sformatf("valid line after invalidate (set %0d, way %0d)", s, w));
            end

    // Checks that a write-back gets an OKAY or EXOKAY response, and reports a bus error otherwise.
    a_wb_okay: assert property ((state == AXI_WR_RESP) && MBValid && MBReady |->
                                (MBResp inside {AXI_OKAY, AXI_EXOKAY}))
        else uvm_report_error("SVA_CACHE_BERR", $sformatf("%s write-back of set %0d way %0d got BRESP %0d",
                              $sampled(flushing) ? "flush" : "eviction", $sampled(CpuIdx_reg),
                              $sampled(fill_way), $sampled(MBResp)));

    int unsigned stall_cycles = 0;
    // Counts consecutive cycles without a hit and checks that the cache does not hang.
    always @(posedge clk)
        if(rst !== 1'b1)
            stall_cycles <= 0;
        else
        begin
            // Checks that CacheHit is not low for 100000 cycles.
            a_no_hang: assert(stall_cycles < 100000)
                else uvm_report_error("SVA_CACHE", "CacheHit low for 100000 cycles: cache hung");
            stall_cycles <= CacheHit ? 0 : (stall_cycles < 100000 ? stall_cycles + 1 : 0);
        end

    bit wb_done = 0;
    logic [IDX_W-1:0] wb_idx;
    logic [WAY_W-1:0] wb_way;
    // Tracks the pending write-back target and checks that its line is clean after the write-back completes.
    always @(posedge clk)
        if(rst)
        begin
            if(wb_done)
                // Checks that a completed write-back leaves its line clean.
                a_wb_cleans: assert(!dirty_reg[wb_idx][wb_way])
                    else uvm_report_error("SVA_CACHE", $sformatf("line still dirty after write-back (set %0d, way %0d)", wb_idx, wb_way));
            wb_done <= (state == AXI_WR_RESP) && MBValid && MBReady;
            wb_idx  <= CpuIdx_reg;
            wb_way  <= fill_way;
        end
        else
            wb_done <= 0;

endmodule
