// Used by none; not listed in files.f.
package mem_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import mem_item_pkg::*;

    // Used by none; not listed in files.f.
    class mem_predictor extends uvm_subscriber #(mem_item);

        `uvm_component_utils(mem_predictor)

        // Constructs the predictor with the given name and parent.
        function new (string name = "mem_predictor", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        uvm_analysis_port #(mem_item) exp_port;
        mem_item exp, exp_clone, shadow_inputs;

        localparam int DEPTH = (2**(FINAL_ADDR_WIDTH-2));

        localparam int DATA_BYTES  = FINAL_DATA_WIDTH / 8;
        localparam int SETS        = CACHE_TOTAL_LINES / CACHE_WAY;
        localparam int LINE_BYTES  = CACHE_LINE_WORDS * DATA_BYTES;
        localparam int TRANSFER_SIZE = $clog2(DATA_BYTES);

        localparam int BYTE_OFF_W  = (DATA_BYTES  > 1)  ? $clog2(DATA_BYTES)  : 0;
        localparam int OFF_W       = (LINE_BYTES  > 1)  ? $clog2(LINE_BYTES)  : 0;
        localparam int IDX_W_RAW   = (SETS        > 1)  ? $clog2(SETS)        : 0;
        localparam int IDX_W       = (IDX_W_RAW   > 0)  ? IDX_W_RAW           : 1;
        localparam int WAY_W       = (CACHE_WAY         > 1)  ? $clog2(CACHE_WAY)         : 1;
        localparam int WORD_W_RAW  = (CACHE_LINE_WORDS  > 1)  ? $clog2(CACHE_LINE_WORDS)  : 0;
        localparam int WORD_W      = (WORD_W_RAW  > 0)  ? WORD_W_RAW          : 1;
        localparam int TAG_W       = FINAL_ADDR_WIDTH - OFF_W - IDX_W_RAW;

        logic signed [FINAL_DATA_WIDTH-1:0] memory [DEPTH];
        logic signed [FINAL_DATA_WIDTH-1:0] cache [SETS][CACHE_WAY][CACHE_LINE_WORDS];
        logic cache_valid [SETS][CACHE_WAY];
        logic [TAG_W-1:0] cache_tag [SETS][CACHE_WAY];
        logic [WAY_W-1:0] cache_victim [SETS];
        logic [3:0] lru_counter [SETS][CACHE_WAY];
        logic cache_dirty [SETS][CACHE_WAY];
        logic [CACHE_WAY-1:0] cache_hit_array;
        logic [WAY_W-1:0] lru_way;
        logic cache_hit;
        logic [IDX_W-1:0] CpuIdx;
        logic [TAG_W-1:0] CpuTag;
        logic [OFF_W-1:0] CpuOffset;
        logic [FINAL_ADDR_WIDTH-1:0] CPUAddr;
        logic [FINAL_ADDR_WIDTH-3:0] OldTagAddr;
        logic [FINAL_ADDR_WIDTH-3:0] AddressAlign;

        logic signed [FINAL_DATA_WIDTH-1:0] q_ReadDataW;
        gpr_t                               q_RdW;
        logic                               q_RegWriteW;
        selector_t                          q_SelectorW;
        logic [FINAL_ADDR_WIDTH-1:0]        q_PCPlus4W;
        logic [FINAL_DATA_WIDTH-1:0]        q_CsrOutW;
        logic signed [FINAL_DATA_WIDTH-1:0] q_ALUOutW;
        fpr_t                               q_RdFW;
        logic [FINAL_DATA_WIDTH-1:0]        q_FPUOutW;
        move_operation_t                    q_MoveOperationW;
        logic                               q_FPURegWriteW;

        // Creates the expected item and the export port, then resets the shadow state.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            exp_port = new("exp_port",this);
            exp      = mem_item::type_id::create("exp");
            reset_shadow();
        endfunction:build_phase

        // Resets the shadow state and clears the reference memory.
        virtual task reset_phase (uvm_phase phase);
            super.reset_phase(phase);
            reset_shadow();
            foreach(memory[i])
                memory[i] = '0;
        endtask:reset_phase

        // Mirror the memory_stage MEM/WB reset block + clear reference memory.
        function void reset_shadow ();
            q_RdW            = zero;
            q_RegWriteW      = 1'b0;
            q_SelectorW      = ALUToReg;
            q_ALUOutW        = '0;
            q_ReadDataW      = '0;
            q_PCPlus4W       = '0;
            q_CsrOutW        = '0;
            q_RdFW           = f0;
            q_FPUOutW        = '0;
            q_MoveOperationW = FPUToFPU;
            q_FPURegWriteW   = 1'b0;
            
            foreach(cache[i,j,k])
                cache[i][j][k] = '0;
            foreach(cache_valid[i,j])
                cache_valid[i][j] = 1'b0;
            foreach(cache_tag[i,j])
                cache_tag[i][j] = '0;
            foreach(cache_victim[i])                
                cache_victim[i] = '0;
            foreach(cache_dirty[i,j])
                cache_dirty[i][j] = 1'b0;
            
            cache_hit = 1'b0;
        endfunction:reset_shadow

        // Computes the reference cache lookup, hit detection, and update for one memory item.
        function void cache_predict (mem_item t);
            CPUAddr = t.ALUOutM[FINAL_ADDR_WIDTH-1:0];
            cache_hit_array = '0;
            cache_hit = 1'b0;
            CpuOffset = CPUAddr[OFF_W-1:0];
            AddressAlign = 'b0;
            AddressAlign = {t.ALUOutM[FINAL_ADDR_WIDTH-1:OFF_W], {(OFF_W - 2){1'b0}}};
            
            if(CACHE_WAY == CACHE_TOTAL_LINES)
            begin
                CpuIdx = '0;
                CpuTag = CPUAddr[FINAL_ADDR_WIDTH-1:OFF_W];
            end
            else
            begin
                CpuIdx = CPUAddr[OFF_W+IDX_W-1:OFF_W];
                CpuTag = CPUAddr[FINAL_ADDR_WIDTH-1:OFF_W+IDX_W];
            end
            
            q_ReadDataW = 0;
            
            if(CACHE_WAY == 1)
            begin:direct_mapped
                if(t.MemWriteM && t.CacheHitM)
                begin:write_scenario
                    q_ReadDataW = 0;
                    cache_hit = 1'b0;
                    OldTagAddr = {cache_tag[CpuIdx][0], CpuIdx, {2{1'b0}}};
                    if((cache_valid[CpuIdx][0] == 1'b1) && (cache_tag[CpuIdx][0] == CpuTag))
                    begin
                        cache_hit = 1'b1;
                    end
                    
                    if(cache_hit == 1'b1)
                    begin
                        cache_dirty[CpuIdx][0] = 1'b1;
                        cache[CpuIdx][0][CpuOffset[OFF_W-1:2]] = t.WriteDataM;
                        q_ReadDataW = cache[CpuIdx][0][CpuOffset[OFF_W-1:2]];
                    end
                    else
                    begin 
                        if((cache_valid[CpuIdx][0] == 1'b1) && (cache_dirty[CpuIdx][0] == 1'b1))
                        begin
                            for(int word = 0; word < CACHE_LINE_WORDS; word++)
                            begin
                                memory[OldTagAddr + word] = cache[CpuIdx][0][word];
                            end
                        end
                        
                        for(int word = 0; word < CACHE_LINE_WORDS; word++)
                        begin
                            cache[CpuIdx][0][word] = memory[AddressAlign + word];
                        end
                        cache[CpuIdx][0][CpuOffset[OFF_W-1:2]] = t.WriteDataM;
                        q_ReadDataW = cache[CpuIdx][0][CpuOffset[OFF_W-1:2]];
                        cache_valid[CpuIdx][0] = 1'b1;
                        cache_dirty[CpuIdx][0] = 1'b1;
                        cache_tag[CpuIdx][0] = CpuTag;
                    end
                end:write_scenario
                else if(t.CacheHitM)
                begin:read_scenario
                    OldTagAddr = {cache_tag[CpuIdx][0], CpuIdx, {2{1'b0}}};
                    cache_hit = 1'b0;
                    if((cache_valid[CpuIdx][0] == 1'b1) && (cache_tag[CpuIdx][0] == CpuTag))
                    begin
                        cache_hit = 1'b1;
                    end
                    
                    if(!cache_hit)
                    begin
                        if((cache_valid[CpuIdx][0] == 1'b1) && (cache_dirty[CpuIdx][0] == 1'b1))
                        begin
                            for(int word = 0; word < CACHE_LINE_WORDS; word++)
                            begin
                                memory[OldTagAddr + word] = cache[CpuIdx][0][word];
                            end
                        end
                        cache_valid[CpuIdx][0] = 1'b1;
                        cache_dirty[CpuIdx][0] = 1'b0;
                        cache_tag[CpuIdx][0] = CpuTag;
                        for(int word = 0; word < CACHE_LINE_WORDS; word++)
                        begin
                            cache[CpuIdx][0][word] = memory[AddressAlign + word];
                        end
                        q_ReadDataW = cache[CpuIdx][0][CpuOffset[OFF_W-1:2]];
                    end
                    else
                    begin
                        q_ReadDataW = cache[CpuIdx][0][CpuOffset[OFF_W-1:2]];
                    end
                end:read_scenario
            end:direct_mapped
            else
            begin:set_associative
                foreach(cache_hit_array[i])
                    cache_hit_array[i] = 1'b0;
                cache_hit = 1'b0;
                for(int way = 0; way < CACHE_WAY; way++)
                begin
                    if(cache_valid[CpuIdx][way] && (cache_tag[CpuIdx][way] == CpuTag))
                    begin
                        cache_hit_array[way] = 1'b1;
                        cache_hit = 1'b1;
                    end
                end

                lru_way = '0;
                for(int way = 1; way < CACHE_WAY; way++)
                begin
                    if(lru_counter[CpuIdx][way] < lru_counter[CpuIdx][lru_way])
                        lru_way = WAY_W'(way);
                end
                cache_victim[CpuIdx] = lru_way;
                for(int way = CACHE_WAY - 1; way >= 0; way--)
                begin
                    if(!cache_valid[CpuIdx][way])
                        cache_victim[CpuIdx] = WAY_W'(way);
                end

                if(CACHE_WAY == CACHE_TOTAL_LINES)
                    OldTagAddr = {cache_tag[CpuIdx][cache_victim[CpuIdx]], {(OFF_W-2){1'b0}}};
                else
                    OldTagAddr = {cache_tag[CpuIdx][cache_victim[CpuIdx]], CpuIdx, {(OFF_W-2){1'b0}}};

                q_ReadDataW = 0;
                if(cache_hit && t.CacheHitM)
                begin
                    for(int way = 0; way < CACHE_WAY; way++)
                        if(cache_hit_array[way])
                            q_ReadDataW = cache[CpuIdx][way][CpuOffset[OFF_W-1:2]];
                end

                if(t.MemWriteM && t.CacheHitM)
                begin:write_way_scenario
                    if(cache_hit)
                    begin:write_hit
                        for(int way = 0; way < CACHE_WAY; way++)
                        begin
                            if(cache_hit_array[way])
                            begin
                                cache_dirty[CpuIdx][way] = 1'b1;
                                cache[CpuIdx][way][CpuOffset[OFF_W-1:2]] = t.WriteDataM;
                                q_ReadDataW = cache[CpuIdx][way][CpuOffset[OFF_W-1:2]];
                            end
                        end
                    end:write_hit
                    else
                    begin:write_allocate
                        if(cache_valid[CpuIdx][cache_victim[CpuIdx]] && cache_dirty[CpuIdx][cache_victim[CpuIdx]])
                            for(int word = 0; word < CACHE_LINE_WORDS; word++)
                                memory[OldTagAddr + word] = cache[CpuIdx][cache_victim[CpuIdx]][word];
                        for(int word = 0; word < CACHE_LINE_WORDS; word++)
                            cache[CpuIdx][cache_victim[CpuIdx]][word] = memory[AddressAlign + word];
                        cache[CpuIdx][cache_victim[CpuIdx]][CpuOffset[OFF_W-1:2]] = t.WriteDataM;
                        cache_valid[CpuIdx][cache_victim[CpuIdx]] = 1'b1;
                        cache_dirty[CpuIdx][cache_victim[CpuIdx]] = 1'b1;
                        cache_tag[CpuIdx][cache_victim[CpuIdx]]   = CpuTag;
                        q_ReadDataW = cache[CpuIdx][cache_victim[CpuIdx]][CpuOffset[OFF_W-1:2]];
                    end:write_allocate
                end:write_way_scenario
                else if(t.CacheHitM)
                begin:read_way_scenario
                    if(!cache_hit)
                    begin:read_allocate
                        if(cache_valid[CpuIdx][cache_victim[CpuIdx]] && cache_dirty[CpuIdx][cache_victim[CpuIdx]])
                            for(int word = 0; word < CACHE_LINE_WORDS; word++)
                                memory[OldTagAddr + word] = cache[CpuIdx][cache_victim[CpuIdx]][word];
                        for(int word = 0; word < CACHE_LINE_WORDS; word++)
                            cache[CpuIdx][cache_victim[CpuIdx]][word] = memory[AddressAlign + word];
                        cache_valid[CpuIdx][cache_victim[CpuIdx]] = 1'b1;
                        cache_dirty[CpuIdx][cache_victim[CpuIdx]] = 1'b0;
                        cache_tag[CpuIdx][cache_victim[CpuIdx]]   = CpuTag;
                        q_ReadDataW = cache[CpuIdx][cache_victim[CpuIdx]][CpuOffset[OFF_W-1:2]];
                    end:read_allocate
                end:read_way_scenario

                if(t.CacheHitM)
                begin
                    for(int way = 0; way < CACHE_WAY; way++)
                    begin
                        if(cache_hit_array[way])
                        begin
                            if(lru_counter[CpuIdx][way] < 4'hF)
                                lru_counter[CpuIdx][way]++;
                        end
                        else
                        begin
                            if(lru_counter[CpuIdx][way] > 0)
                                lru_counter[CpuIdx][way]--;
                        end
                    end
                end
            end:set_associative
        endfunction:cache_predict

        // Copies the current *M inputs into the *W shadow registers for the next cycle.
        function void update_shadow (mem_item t);
            q_RdW            = t.RdM;
            q_RegWriteW      = t.RegWriteM;
            q_SelectorW      = t.SelectorM;
            q_ALUOutW        = t.ALUOutM;
            q_CsrOutW        = t.CsrOutM;
            q_PCPlus4W       = t.PCPlus4M;
            q_RdFW           = t.RdFM;
            q_FPUOutW        = t.FPUOutM;
            q_MoveOperationW = t.MoveOperationM;
            q_FPURegWriteW   = t.FPURegWriteM;
        endfunction:update_shadow

        // Emits the expected item from the current shadow, then advances the shadow with the new item.
        virtual function void write (mem_item t);
            if(!t.rst)
                reset_shadow();

            exp.ReadDataW      = q_ReadDataW;
            exp.RdW            = q_RdW;
            exp.RegWriteW      = q_RegWriteW;
            exp.SelectorW      = q_SelectorW;
            exp.PCPlus4W       = q_PCPlus4W;
            exp.CsrOutW        = q_CsrOutW;
            exp.ALUOutW        = q_ALUOutW;
            exp.RdFW           = q_RdFW;
            exp.FPUOutW        = q_FPUOutW;
            exp.MoveOperationW = q_MoveOperationW;
            exp.FPURegWriteW   = q_FPURegWriteW;
            foreach(exp.memory[i])
                exp.memory[i] = memory[i];

            if(!(shadow_inputs == null))
                exp.copy_inputs(shadow_inputs);

            if(!$cast(exp_clone, exp.clone()))
                `uvm_fatal("MEM_PRED", "Failed to clone expected item - check for non-cloneable fields")
            else
                exp_port.write(exp_clone);

            if(t.rst)
            begin
                update_shadow(t);
                cache_predict(t);
            end

            if(!$cast(shadow_inputs, t.clone()))
                `uvm_fatal("MEM_PRED", "Failed to clone input item for shadow - check for non-cloneable fields")
        endfunction:write
    endclass:mem_predictor
endpackage:mem_predictor_pkg
