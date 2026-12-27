// Used by ddr5_env_pkg.
package ddr5_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import axi_item_pkg::*;
    import apb_item_pkg::*;
    import ddr5_tb_pkg::*;
    import ddr5_item_pkg::*;
    import ddr5_reg_pkg::*;

    `uvm_analysis_imp_decl(_caxi)
    `uvm_analysis_imp_decl(_capb)

    localparam int TURN_ACT_ACT  = 8;
    localparam int TURN_RD_RD    = 8;
    localparam int TURN_RD_WR    = 8;
    localparam int TURN_WR_WR    = 8;
    localparam int GAP_BANK_OVER = 0;
    localparam int DLLK_SLACK    = 4;

    localparam int CH_AW = 0;
    localparam int CH_W  = 1;
    localparam int CH_B  = 2;
    localparam int CH_AR = 3;
    localparam int CH_R  = 4;

    // Used by ddr5_env as the functional coverage, sampled from the monitors, the pins and the request queue observations.
    class ddr5_subscriber extends uvm_subscriber #(ddr5_item);

        `uvm_component_utils(ddr5_subscriber)

        uvm_analysis_imp_caxi #(axi_item, ddr5_subscriber) axi_imp;
        uvm_analysis_imp_capb #(apb_item, ddr5_subscriber) apb_imp;

        virtual axi_agent_interface axi_vif;
        virtual apb_interface       apb_vif;
        virtual ddr5_phy_interface  phy_vif;

        ddr5_reg_model regs;

        longint      axi_now;
        int          ch_state [5];
        int          ch_wait [5];
        bit          ch_ready_was [5];
        int          w_beat;
        int          r_beat;
        longint      aw_at [$];
        int          aw_len [$];
        bit          aw_idle [$];
        longint      w_at [$];
        int          writes_open;
        int          reads_open;
        int          push_seen;
        int          both_count;
        bit          last_grant;
        bit          full_seen;
        bit          full_since_push;
        bit          rlast_seen;
        longint      ready_at = -1;

        int          init_code;
        int          txn_state [int unsigned];
        bit          block_done [bit [26:0]];
        longint      block_resp [bit [26:0]];
        bit          block_write [bit [26:0]];
        bit          block_partial [bit [26:0]];
        bit [15:0]   block_id [bit [26:0]];
        longint      block_end [bit [26:0]];
        int          write_size [bit [25:0]];

        int          prev_cmd = -1;
        longint      prev_cyc;
        int          prev_mra;
        int          prev_op;
        int          prev_col = -1;
        longint      col_cyc;
        bit [3:0]    col_bank;
        longint      act_cyc = -1;
        bit [3:0]    act_bank;
        int          act_stream;
        longint      t_act [int unsigned];
        longint      t_col [int unsigned];
        int          col_kind [int unsigned];
        bit          col_partial [int unsigned];
        bit [15:0]   bank_row [int unsigned];
        longint      t_dll = -1;
        longint      next_due = -1;
        bit          saw_rd;
        bit          saw_wr;
        int          cmd_hist [$];
        longint      cyc_hist [$];
        int          credits_was;
        int          answer_phase;
        bit          first_cmd = 1;

        covergroup Burst_cg with function sample (int burst, int dir, int aligned, int size);
            Burst_cp:   coverpoint burst { bins fixed_b = {0}; bins incr_b = {1}; bins wrap_b = {2}; bins reserved_b = {3}; }
            Dir_cp:     coverpoint dir { bins rd = {0}; bins wr = {1}; }
            Aligned_cp: coverpoint aligned { bins no = {0}; bins yes = {1}; }
            Size_cp:    coverpoint size { bins size_b[] = {[0:$clog2(AXI_DB)]}; bins above = {[$clog2(AXI_DB)+1:7]}; }
            Burst_x_Dir_cx:          cross Burst_cp, Dir_cp;
            Burst_x_Aligned_x_Size_cx: cross Burst_cp, Aligned_cp, Size_cp
            {
                ignore_bins wrap_unaligned = binsof(Burst_cp.wrap_b) && binsof(Aligned_cp.no);
                ignore_bins refused_forms = binsof(Burst_cp.reserved_b) || binsof(Size_cp.above);
                ignore_bins byte_unaligned = binsof(Aligned_cp.no) && binsof(Size_cp) intersect {0};
            }
        endgroup:Burst_cg

        covergroup Size_cg with function sample (int size, int lane, int dir, int wsize, int narrow, int burst, int len);
            Size_cp:  coverpoint size { bins size_b[] = {[0:$clog2(AXI_DB)]}; }
            Lane_cp:  coverpoint lane { bins lane_b[] = {[0:AXI_DB-1]}; }
            Dir_cp:   coverpoint dir { bins rd = {0}; bins wr = {1}; }
            Wsize_cp: coverpoint wsize iff(wsize >= 0) { bins size_b[] = {[0:$clog2(AXI_DB)]}; }
            Narrow_cp: coverpoint narrow { bins full_width = {0}; bins narrow_width = {1}; }
            Burst_cp: coverpoint burst { bins fixed_b = {0}; bins incr_b = {1}; bins wrap_b = {2}; }
            Size_x_Lane_x_Dir_cx: cross Size_cp, Lane_cp, Dir_cp;
            Write_x_Read_cx:      cross Wsize_cp, Size_cp;
            Narrow_x_Burst_cx:    cross Narrow_cp, Burst_cp;
            WrapLen_cp: coverpoint len iff(burst == 2) { bins beats[] = {1, 3, 7, 15}; }
            Burst_x_Size_x_Lane_cx: cross Burst_cp, Size_cp, Lane_cp
            {
                ignore_bins wrap_unaligned = Burst_x_Size_x_Lane_cx with (Burst_cp == 2 && (Lane_cp % (1 << Size_cp)) != 0);
            }
            Wrap_x_Size_x_Lane_cx: cross WrapLen_cp, Size_cp, Lane_cp
            {
                ignore_bins wrap_unaligned = Wrap_x_Size_x_Lane_cx with ((Lane_cp % (1 << Size_cp)) != 0);
            }
        endgroup:Size_cg

        covergroup Len_cg with function sample (int dir, int burst, int size, int len);
            Dir_cp:   coverpoint dir { bins rd = {0}; bins wr = {1}; }
            Burst_cp: coverpoint burst { bins fixed_b = {0}; bins incr_b = {1}; bins wrap_b = {2}; }
            Size_cp:  coverpoint size { bins size_b[] = {[0:$clog2(AXI_DB)]}; }
            Len_cp:   coverpoint len { bins l1 = {0}; bins l2 = {1}; bins l3_15 = {[2:14]}; bins l16 = {15}; bins l17_254 = {[16:253]};
                                       bins l255 = {254}; bins l256 = {255}; }
            Shape_cx: cross Dir_cp, Burst_cp, Size_cp, Len_cp
            {
                ignore_bins fixed_long = binsof(Burst_cp.fixed_b) && binsof(Len_cp) intersect {[16:255]};
                ignore_bins wrap_length = binsof(Burst_cp.wrap_b) && (binsof(Len_cp.l1) || binsof(Len_cp) intersect {[16:255]});
            }
        endgroup:Len_cg

        covergroup Page_cg with function sample (int at_start, int at_end, int dir);
            Start_cp: coverpoint at_start { bins no = {0}; bins yes = {1}; }
            End_cp:   coverpoint at_end { bins no = {0}; bins yes = {1}; }
            Dir_cp:   coverpoint dir { bins rd = {0}; bins wr = {1}; }
            Start_x_Dir_cx: cross Start_cp, Dir_cp;
            End_x_Dir_cx:   cross End_cp, Dir_cp;
        endgroup:Page_cg

        covergroup Id_cg with function sample (int kind, int dir, int width);
            Id_cp:    coverpoint kind { bins zero = {0}; bins ones = {1}; bins one_hot = {2}; bins other = {3}; }
            Dir_cp:   coverpoint dir { bins rd = {0}; bins wr = {1}; }
            Width_cp: coverpoint width { bins w1 = {1}; bins w4 = {4}; }
            Id_x_Dir_cx: cross Id_cp, Dir_cp;
            Id_x_Width_cx: cross Id_cp, Width_cp
            {
                ignore_bins one_bit_id = binsof(Width_cp.w1) && (binsof(Id_cp.one_hot) || binsof(Id_cp.other));
            }
        endgroup:Id_cg

        covergroup Resp_cg with function sample (int resp, int cause, int dir, int state, int len, int size);
            Resp_cp:  coverpoint resp { bins okay = {0}; bins slverr = {2}; }
            Cause_cp: coverpoint cause { bins served = {0}; bins burst_type = {1}; bins size_above = {2}; bins not_ready = {3}; }
            Dir_cp:   coverpoint dir { bins rd = {0}; bins wr = {1}; }
            State_cp: coverpoint state { bins unstarted = {0}; bins starting[] = {[1:10]}; bins operating = {11}; }
            Phase_cp: coverpoint state { bins unstarted = {0}; bins starting = {[1:10]}; bins operating = {11}; }
            Len_cp:   coverpoint len { bins l1 = {0}; bins l2 = {1}; bins l16 = {15}; bins l256 = {255}; bins other = default; }
            Size_cp:  coverpoint size { bins size_b[] = {[0:$clog2(AXI_DB)]}; bins above = {[$clog2(AXI_DB)+1:7]}; }
            Resp_x_Dir_cx:  cross Resp_cp, Dir_cp;
            Resp_x_Len_cx:  cross Resp_cp, Len_cp;
            Cause_x_Dir_x_Size_cx: cross Cause_cp, Dir_cp, Size_cp
            {
                ignore_bins legal_size_cause = binsof(Cause_cp.size_above) && !binsof(Size_cp.above);
                ignore_bins above_size_cause = (binsof(Cause_cp.served) || binsof(Cause_cp.not_ready)) && binsof(Size_cp.above);
            }
            Cause_x_Dir_x_Phase_cx: cross Cause_cp, Dir_cp, Phase_cp
            {
                ignore_bins served_before_ready = binsof(Cause_cp.served) && !binsof(Phase_cp.operating);
                ignore_bins refused_operating = binsof(Cause_cp.not_ready) && binsof(Phase_cp.operating);
            }
            NotReady_x_Dir_x_State_cx: cross Cause_cp, Dir_cp, State_cp
            {
                ignore_bins other_causes = !binsof(Cause_cp.not_ready);
                ignore_bins refused_operating = binsof(State_cp.operating);
            }
        endgroup:Resp_cg

        covergroup Strobe_cg with function sample (int kind, int pos, int inactive, int size);
            Strobe_cp:   coverpoint kind { bins none = {0}; bins one = {1}; bins sparse = {2}; bins all_lanes = {3}; }
            Beat_cp:     coverpoint pos { bins first_beat = {0}; bins middle_beat = {1}; bins last_beat = {2}; }
            Inactive_cp: coverpoint inactive iff(inactive >= 0) { bins zero = {0}; bins nonzero = {1}; }
            Size_cp:     coverpoint size { bins size_b[] = {[0:$clog2(AXI_DB)]}; }
            Strobe_x_Beat_cx:   cross Strobe_cp, Beat_cp;
            Inactive_x_Size_cx: cross Inactive_cp, Size_cp;
        endgroup:Strobe_cg

        covergroup Mask_cg with function sample (int index, int value, int wr_p);
            Index_cp: coverpoint index { bins byte_b[] = {[0:31]}; }
            Value_cp: coverpoint value { bins masked = {0}; bins written = {1}; }
            WrP_cp:   coverpoint wr_p { bins partial = {0}; bins full_block = {1}; }
            Index_x_Value_cx: cross Index_cp, Value_cp;
        endgroup:Mask_cg

        covergroup Block_cg with function sample (int count, int blocks, int burst, int full_q, int writes);
            Count_cp:  coverpoint count iff(count >= 0) { bins c0 = {0}; bins c1 = {1}; bins c2_30 = {[2:30]}; bins c31 = {31}; bins c32 = {32}; }
            Blocks_cp: coverpoint blocks iff(blocks >= 0) { bins one = {1}; bins two = {2}; bins more = {[3:$]}; }
            Burst_cp:  coverpoint burst { bins fixed_b = {0}; bins incr_b = {1}; bins wrap_b = {2}; }
            Full_cp:   coverpoint full_q { bins no = {0}; bins yes = {1}; }
            Writes_cp: coverpoint writes iff(writes >= 0) { bins none = {0}; bins one = {1}; bins more = {[2:$]}; }
            Blocks_x_Burst_cx: cross Blocks_cp, Burst_cp
            {
                ignore_bins fixed_one_address = binsof(Burst_cp.fixed_b) && binsof(Blocks_cp) intersect {[2:$]};
                ignore_bins short_wrap = binsof(Burst_cp.wrap_b) && binsof(Blocks_cp.more) iff (16 * AXI_DB <= 64);
            }
            Full_x_Writes_cx: cross Full_cp, Writes_cp;
        endgroup:Block_cg

        covergroup Handshake_cg with function sample (int ch, int state, int order, int delay, int pos, int quiet);
            Quiet_cp:   coverpoint quiet iff(quiet >= 0) { bins after_reset = {0}; bins after_rlast = {1}; }
            Channel_cp: coverpoint ch { bins aw = {CH_AW}; bins w = {CH_W}; bins b = {CH_B}; bins ar = {CH_AR}; bins r = {CH_R}; }
            State_cp:   coverpoint state { bins idle = {0}; bins waiting_valid = {1}; bins stalled = {2}; bins transfer = {3}; }
            Order_cp:   coverpoint order iff(order >= 0) { bins ready_first = {0}; bins together = {1}; bins valid_first = {2}; }
            Delay_cp:   coverpoint delay iff(delay >= 0) { bins d0 = {0}; bins d1 = {1}; bins d2 = {2}; bins d3_8 = {[3:8]}; bins d9 = {[9:$]}; }
            Beat_cp:    coverpoint pos iff(pos >= 0) { bins first_beat = {0}; bins middle_beat = {1}; bins last_beat = {2}; }
            Channel_x_State_cx: cross Channel_cp, State_cp;
            Channel_x_Order_cx: cross Channel_cp, Order_cp;
            Channel_x_Delay_cx: cross Channel_cp, Delay_cp;
            Channel_x_Beat_cx:  cross Channel_cp, Beat_cp
            {
                ignore_bins one_beat_channels = binsof(Channel_cp.aw) || binsof(Channel_cp.b) || binsof(Channel_cp.ar);
            }
        endgroup:Handshake_cg

        covergroup WOrder_cg with function sample (int order, int len, int idle);
            Order_cp: coverpoint order { bins data_first = {0}; bins together = {1}; bins address_first = {2}; }
            Len_cp:   coverpoint len { bins l1 = {0}; bins l2 = {1}; bins l3_15 = {[2:14]}; bins l16 = {15}; bins longer = {[16:255]}; }
            Idle_cp:  coverpoint idle { bins busy = {0}; bins idle = {1}; }
            Order_x_Len_cx:  cross Order_cp, Len_cp;
            Order_x_Idle_cx: cross Order_cp, Idle_cp;
        endgroup:WOrder_cg

        covergroup Hazard_cg with function sample (int pair, int same_id, int distance, int acceptance, int partial);
            Pair_cp:     coverpoint pair { bins ww = {3}; bins wr = {2}; bins rw = {1}; bins rr = {0}; }
            Id_cp:       coverpoint same_id { bins different = {0}; bins same = {1}; }
            Distance_cp: coverpoint distance { bins overlapped = {-1}; bins at_end = {[0:1]}; bins next = {2}; bins more = {[3:$]}; }
            Accept_cp:   coverpoint acceptance iff(acceptance >= 0) { bins first_bvalid = {0}; bins bready_low = {1}; bins after_resp = {2}; }
            Partial_cp:  coverpoint partial { bins full_write = {0}; bins partial_write = {1}; }
            Pair_x_Id_x_Distance_cx: cross Pair_cp, Id_cp, Distance_cp
            {
                ignore_bins one_per_direction = (binsof(Pair_cp.rr) || binsof(Pair_cp.ww)) && binsof(Distance_cp.overlapped);
            }
            Accept_x_Partial_cx:     cross Accept_cp, Partial_cp;
        endgroup:Hazard_cg

        covergroup Grant_cg with function sample (int waiting, int alternate, int clock_set, int full_q, int empty_q);
            Waiting_cp:   coverpoint waiting iff(waiting > 0) { bins one = {1}; bins two = {2}; bins three = {[3:$]}; }
            Alternate_cp: coverpoint alternate iff(waiting > 1) { bins no = {0}; bins yes = {1}; }
            Clock_cp:     coverpoint clock_set { bins slow = {100}; bins equal = {400}; bins fast = {533}; }
            Full_cp:      coverpoint full_q { bins no = {0}; bins yes = {1}; }
            Empty_cp:     coverpoint empty_q { bins no = {0}; bins yes = {1}; }
            Clock_x_Full_cx:  cross Clock_cp, Full_cp;
            Clock_x_Empty_cx: cross Clock_cp, Empty_cp;
        endgroup:Grant_cg

        covergroup ApbState_cg with function sample (int prev, int state, int write, int gap_len, int prev_write, int at_reset, int other);
            Prev_cp:   coverpoint prev iff(at_reset == 0) { bins idle = {0}; bins setup = {1}; bins access = {2}; }
            State_cp:  coverpoint state { bins idle = {0}; bins setup = {1}; bins access = {2}; }
            Write_cp:  coverpoint write iff(state != 0) { bins rd = {0}; bins wr = {1}; }
            Idle_cp:   coverpoint gap_len iff(gap_len >= 0) { bins none = {0}; bins one = {1}; bins many = {[2:$]}; }
            Last_cp:   coverpoint prev_write iff(gap_len >= 0 && prev_write >= 0) { bins rd = {0}; bins wr = {1}; }
            Reset_cp:  coverpoint at_reset { bins running = {0}; bins reset = {1}; }
            Other_cp:  coverpoint other { bins quiet = {0}; bins busy_bus = {1}; }
            Prev_x_State_cx: cross Prev_cp, State_cp
            {
                ignore_bins phase_order = (binsof(Prev_cp.idle) && binsof(State_cp.access)) || (binsof(Prev_cp.setup) && !binsof(State_cp.access))
                                          || (binsof(Prev_cp.access) && binsof(State_cp.access));
            }
            State_x_Write_cx: cross State_cp, Write_cp
            {
                ignore_bins idle_direction = binsof(State_cp.idle);
            }
            Last_x_Write_cx:  cross Last_cp, Write_cp;
            State_x_Reset_cx: cross State_cp, Reset_cp;
        endgroup:ApbState_cg

        covergroup Reg_cg with function sample (int addr, int write, int started);
            Reg_cp:     coverpoint addr { bins map[] = {R_CTRL, R_STATUS, R_REFRESH, R_TINIT1, R_TINIT3, R_TINIT4, R_TXPR, R_TMRW, R_TMRD, R_TZQCAL,
                                                        R_TZQLAT, R_TDLLK, R_TRCD, R_TRC, R_TRDA, R_TWRA, R_TWTRL, R_TWTRS, R_TRFC1, R_TREFI}; }
            Dir_cp:     coverpoint write { bins rd = {0}; bins wr = {1}; }
            Started_cp: coverpoint started { bins no = {0}; bins yes = {1}; }
            Reg_x_Dir_x_Started_cx: cross Reg_cp, Dir_cp, Started_cp;
        endgroup:Reg_cg

        covergroup Pstrb_cg with function sample (int addr, int strb);
            Reg_cp:   coverpoint addr { bins map[] = {R_CTRL, R_REFRESH, R_TINIT1, R_TINIT3, R_TINIT4, R_TXPR, R_TMRW, R_TMRD, R_TZQCAL,
                                                      R_TZQLAT, R_TDLLK, R_TRCD, R_TRC, R_TRDA, R_TWRA, R_TWTRL, R_TWTRS, R_TRFC1, R_TREFI}; }
            Pstrb_cp: coverpoint strb { bins value[] = {[0:15]}; }
            Pstrb_x_Reg_cx: cross Pstrb_cp, Reg_cp;
        endgroup:Pstrb_cg

        covergroup Time_cg with function sample (int addr, int larger);
            Reg_cp:    coverpoint addr { bins map[] = {R_TINIT1, R_TINIT3, R_TINIT4, R_TXPR, R_TMRW, R_TMRD, R_TZQCAL, R_TZQLAT, R_TDLLK,
                                                       R_TRCD, R_TRC, R_TRDA, R_TWRA, R_TWTRL, R_TWTRS, R_TRFC1, R_TREFI}; }
            Larger_cp: coverpoint larger { bins equal = {0}; bins above = {1}; }
            Reg_x_Larger_cx: cross Reg_cp, Larger_cp;
        endgroup:Time_cg

        covergroup Pslverr_cg with function sample (int cause, int write);
            Cause_cp: coverpoint cause { bins none = {0}; bins locked = {1}; bins status = {2}; bins unmapped = {3}; bins unaligned = {4}; }
            Dir_cp:   coverpoint write { bins rd = {0}; bins wr = {1}; }
            Cause_x_Dir_cx: cross Cause_cp, Dir_cp
            {
                ignore_bins reads_are_permitted = (binsof(Cause_cp.locked) || binsof(Cause_cp.status)) && binsof(Dir_cp.rd);
            }
        endgroup:Pslverr_cg

        covergroup Cmd_cg with function sample (int cmd, int prev, int adjacent);
            Cmd_cp:      coverpoint cmd { bins act = {DDR5_ACT}; bins rd = {DDR5_RD}; bins wr = {DDR5_WR}; bins refab = {DDR5_REF};
                                          bins mrw = {DDR5_MRW}; bins mpc = {DDR5_MPC}; }
            Prev_cp:     coverpoint prev iff(prev >= 0) { bins act = {DDR5_ACT}; bins rd = {DDR5_RD}; bins wr = {DDR5_WR}; bins refab = {DDR5_REF};
                                                          bins mrw = {DDR5_MRW}; bins mpc = {DDR5_MPC}; }
            Adjacent_cp: coverpoint adjacent { bins no = {0}; bins yes = {1}; }
            Prev_x_Cmd_cx: cross Prev_cp, Cmd_cp
            {
                ignore_bins traffic_before_init_end = (binsof(Prev_cp.mrw) || binsof(Prev_cp.mpc)) && (binsof(Cmd_cp.act) || binsof(Cmd_cp.rd) || binsof(Cmd_cp.wr));
                ignore_bins init_after_traffic = (binsof(Prev_cp.act) || binsof(Prev_cp.rd) || binsof(Prev_cp.wr) || binsof(Prev_cp.refab))
                                                 && (binsof(Cmd_cp.mrw) || binsof(Cmd_cp.mpc));
                ignore_bins init_order = (binsof(Prev_cp.mrw) && binsof(Cmd_cp.mpc)) || (binsof(Prev_cp.mpc) && binsof(Cmd_cp.refab));
                ignore_bins closed_banks_after_refresh = binsof(Prev_cp.refab) && (binsof(Cmd_cp.rd) || binsof(Cmd_cp.wr));
                ignore_bins open_request_ends_first = binsof(Prev_cp.act) && binsof(Cmd_cp.refab);
            }
        endgroup:Cmd_cg

        covergroup Bank_cg with function sample (int bank, int bit31, int dir);
            Bank_cp:  coverpoint bank iff(bank >= 0) { bins bank_b[] = {[0:15]}; }
            Bit31_cp: coverpoint bit31 iff(bit31 >= 0) { bins zero = {0}; bins one = {1}; }
            Dir_cp:   coverpoint dir iff(bit31 >= 0) { bins rd = {0}; bins wr = {1}; }
            Bit31_x_Dir_cx: cross Bit31_cp, Dir_cp;
        endgroup:Bank_cg

        covergroup RowBit_cg with function sample (int index, int value);
            Index_cp: coverpoint index { bins row_b[] = {[0:15]}; }
            Value_cp: coverpoint value { bins zero = {0}; bins one = {1}; }
            Index_x_Value_cx: cross Index_cp, Value_cp;
        endgroup:RowBit_cg

        covergroup ColBit_cg with function sample (int index, int value, int kind);
            Index_cp: coverpoint index { bins col_b[] = {[0:5]}; }
            Value_cp: coverpoint value { bins zero = {0}; bins one = {1}; }
            Kind_cp:  coverpoint kind { bins rd = {0}; bins wr_full = {1}; bins wr_partial = {2}; }
            Kind_x_Index_x_Value_cx: cross Kind_cp, Index_cp, Value_cp;
        endgroup:ColBit_cg

        covergroup BankGap_cg with function sample (int kind, int excess, int partial, int relation);
            Kind_cp:     coverpoint kind iff(kind >= 0) { bins rd = {0}; bins wr = {1}; }
            Excess_cp:   coverpoint excess iff(kind >= 0) { bins minimum = {[0:GAP_BANK_OVER]}; bins near_b = {[GAP_BANK_OVER+1:GAP_BANK_OVER+3]};
                                                            bins more = {[GAP_BANK_OVER+4:$]}; }
            Partial_cp:  coverpoint partial iff(kind == 1) { bins full_write = {0}; bins partial_write = {1}; }
            Relation_cp: coverpoint relation iff(relation >= 0) { bins same_row = {0}; bins other_row = {1}; bins other_bank = {2}; }
            Kind_x_Excess_cx:    cross Kind_cp, Excess_cp;
            Excess_x_Partial_cx: cross Excess_cp, Partial_cp;
        endgroup:BankGap_cg

        covergroup Turn_cg with function sample (int pair, int relation, int partial, int act_relation, int distance, int stream);
            Pair_cp:     coverpoint pair iff(pair >= 0) { bins rr = {0}; bins rw = {1}; bins wr = {2}; bins ww = {3}; }
            Relation_cp: coverpoint relation iff(pair >= 0) { bins same_bank = {0}; bins same_group = {1}; bins other_group = {2}; }
            Partial_cp:  coverpoint partial iff(pair == 3) { bins full_write = {0}; bins partial_write = {1}; }
            Act_cp:      coverpoint act_relation iff(act_relation >= 0) { bins same_bank = {0}; bins same_group = {1}; bins other_group = {2}; }
            ActTight_cp: coverpoint distance iff(act_relation >= 0) { bins smallest = {[0:TURN_ACT_ACT]}; bins more = {[TURN_ACT_ACT+1:$]}; }
            ReadRead_cp: coverpoint distance iff(pair == 0) { bins smallest = {[0:TURN_RD_RD]}; bins more = {[TURN_RD_RD+1:$]}; }
            ReadWrite_cp: coverpoint distance iff(pair == 1) { bins smallest = {[0:TURN_RD_WR]}; bins more = {[TURN_RD_WR+1:$]}; }
            Stream_cp:   coverpoint stream iff(act_relation >= 0) { bins five = {[5:$]}; }
            WriteWrite_cp: coverpoint distance iff(pair == 3) { bins smallest = {[0:TURN_WR_WR]}; bins more = {[TURN_WR_WR+1:$]}; }
            WriteWrite_x_Partial_cx: cross WriteWrite_cp, Partial_cp;
            Pair_x_Relation_cx: cross Pair_cp, Relation_cp;
            Relation_x_Partial_cx: cross Relation_cp, Partial_cp;
        endgroup:Turn_cg

        covergroup Mrw_cg with function sample (int mra, int next_cmd);
            Mr_cp:   coverpoint mra { bins mr0 = {0}; bins mr4 = {4}; bins mr5 = {5}; bins mr6 = {6}; bins mr8 = {8}; }
            Next_cp: coverpoint next_cmd { bins mrw = {DDR5_MRW}; bins refab = {DDR5_REF}; }
            Mr_x_Next_cx: cross Mr_cp, Next_cp
            {
                ignore_bins fixed_order = (binsof(Mr_cp.mr8) && binsof(Next_cp.mrw)) || (!binsof(Mr_cp.mr8) && binsof(Next_cp.refab));
            }
        endgroup:Mrw_cg

        covergroup Mpc_cg with function sample (int op, int next_cmd, int zq_longer);
            Op_cp:   coverpoint op { bins mr13 = {8'h80}; bins dll_reset = {8'h02}; bins zq_start = {8'h05}; bins zq_latch = {8'h04}; }
            Next_cp: coverpoint next_cmd { bins mpc = {DDR5_MPC}; bins mrw = {DDR5_MRW}; }
            Zq_cp:   coverpoint zq_longer iff(op == 8'h04) { bins reset_time = {0}; bins longer = {1}; }
            Op_x_Next_cx: cross Op_cp, Next_cp
            {
                ignore_bins fixed_order = (binsof(Op_cp.zq_latch) && binsof(Next_cp.mpc)) || (!binsof(Op_cp.zq_latch) && binsof(Next_cp.mrw));
            }
        endgroup:Mpc_cg

        covergroup InitState_cg with function sample (int code, int request_dir, int txpr_longer, int dll_slack, int ready_gap);
            Ready_cp: coverpoint ready_gap iff(ready_gap >= 0) { bins d0 = {0}; bins d1 = {1}; bins more = {[2:$]}; }
            State_cp: coverpoint code { bins code_b[] = {[0:11]}; }
            Step_cp:  coverpoint code { bins step[] = (0 => 1), (1 => 2), (2 => 3), (3 => 4), (4 => 5), (5 => 6), (6 => 7), (7 => 8), (8 => 9),
                                                      (9 => 10), (10 => 11);
                                        bins to_reset[] = ([1:11] => 0); }
            Request_cp: coverpoint request_dir iff(request_dir >= 0) { bins rd = {0}; bins wr = {1}; }
            Exit_cp:    coverpoint txpr_longer iff(txpr_longer >= 0) { bins reset_time = {0}; bins longer = {1}; }
            Dllk_cp:    coverpoint dll_slack iff(dll_slack >= 0) { bins decides = {[0:DLLK_SLACK]}; bins other_limit = {[DLLK_SLACK+1:$]}; }
            State_x_Request_cx: cross State_cp, Request_cp;
        endgroup:InitState_cg

        covergroup Training_cg with function sample (int stage, int delay, int fall, int last_cmd, int hang);
            Stage_cp: coverpoint stage { bins one = {0}; bins two = {1}; }
            Delay_cp: coverpoint delay iff(hang == 0) { bins early = {[0:1]}; bins short_b = {[2:50]}; bins late = {[51:500]}; bins very_late = {[501:$]}; }
            Fall_cp:  coverpoint fall iff(hang == 0) { bins fast = {[0:2]}; bins slow = {[3:50]}; bins very_slow = {[51:$]}; }
            Last_cp:  coverpoint last_cmd iff(stage == 1 && hang == 0) { bins cmd[] = {[0:4]}; }
            Hang_cp:  coverpoint hang { bins ends = {0}; bins no_end = {1}; }
            Stage_x_Delay_cx: cross Stage_cp, Delay_cp;
            Stage_x_Fall_cx:  cross Stage_cp, Fall_cp;
            Stage_x_Hang_cx:  cross Stage_cp, Hang_cp;
        endgroup:Training_cg

        covergroup Refresh_cg with function sample (int rate, int sched, int delay, int traffic, int change, int stalled);
            Rate_cp:    coverpoint rate { bins fast = {0}; bins slow = {1}; }
            Sched_cp:   coverpoint sched iff(sched >= 0) { bins idle = {0}; bins after_act = {1}; bins after_rd = {2}; bins after_wr = {3}; }
            Delay_cp:   coverpoint delay iff(sched >= 0) { bins on_time = {[0:8]}; bins late = {[9:32]}; bins later = {[33:$]}; }
            Traffic_cp: coverpoint traffic iff(traffic >= 0) { bins idle = {0}; bins reads = {1}; bins writes = {2}; bins mixed = {3}; }
            Change_cp:  coverpoint change iff(change >= 0) { bins early_to_fast = {0}; bins late_to_fast = {1}; bins early_to_slow = {2}; bins late_to_slow = {3}; }
            Stalled_cp: coverpoint stalled { bins no = {0}; bins refresh_beside_stall = {1}; bins write_done_beside_stall = {2}; }
            Rate_x_Sched_cx:   cross Rate_cp, Sched_cp;
            Rate_x_Delay_cx:   cross Rate_cp, Delay_cp;
            Rate_x_Traffic_cx: cross Rate_cp, Traffic_cp;
        endgroup:Refresh_cg

        covergroup PhyDelay_cg with function sample (int delay, int random, int word_gap, int reads);
            Delay_cp:  coverpoint delay { bins d0 = {0}; bins d1 = {1}; bins short_b = {[2:10]}; bins long_b = {[11:$]}; }
            Random_cp: coverpoint random { bins fixed_delay = {0}; bins changing = {1}; }
            Gap_cp:    coverpoint word_gap { bins none = {0}; bins one = {1}; bins several = {[2:$]}; }
            Reads_cp:  coverpoint reads { bins count[] = {[0:4]}; }
            Delay_x_Reads_cx: cross Delay_cp, Reads_cp
            {
                ignore_bins read_holds_a_credit = binsof(Reads_cp) intersect {0};
            }
            Gap_x_Reads_cx: cross Gap_cp, Reads_cp
            {
                ignore_bins read_holds_a_credit = binsof(Reads_cp) intersect {0};
            }
        endgroup:PhyDelay_cg

        covergroup Reset_cg with function sample (int ch, int ch_st, int code, int last_cmd, int reads, int answer, int stopped);
            Channel_cp: coverpoint ch { bins aw = {CH_AW}; bins w = {CH_W}; bins b = {CH_B}; bins ar = {CH_AR}; bins r = {CH_R}; }
            State_cp:   coverpoint ch_st { bins idle = {0}; bins waiting_valid = {1}; bins stalled = {2}; bins transfer = {3}; }
            Init_cp:    coverpoint code { bins code_b[] = {[0:11]}; }
            Sched_cp:   coverpoint last_cmd iff(last_cmd >= 0) { bins act = {DDR5_ACT}; bins rd = {DDR5_RD}; bins wr = {DDR5_WR}; bins refab = {DDR5_REF};
                                                                 bins mrw = {DDR5_MRW}; bins mpc = {DDR5_MPC}; }
            Reads_cp:   coverpoint reads { bins count[] = {[0:4]}; }
            Answer_cp:  coverpoint answer iff(reads > 0) { bins answer_before = {0}; bins answer_during = {1}; bins answer_after = {2}; }
            Clock_cp:   coverpoint stopped { bins running = {0}; bins stopped = {1}; }
            Channel_x_State_cx: cross Channel_cp, State_cp;
            Reads_x_Answer_cx:  cross Reads_cp, Answer_cp
            {
                ignore_bins no_read_in_progress = binsof(Reads_cp) intersect {0};
            }
        endgroup:Reset_cg

        // Constructs the covergroups.
        function new (string name = "ddr5_subscriber", uvm_component parent = null);
            super.new(name, parent);
            Burst_cg = new();
            Size_cg = new();
            Len_cg = new();
            Page_cg = new();
            Id_cg = new();
            Resp_cg = new();
            Strobe_cg = new();
            Mask_cg = new();
            Block_cg = new();
            Handshake_cg = new();
            WOrder_cg = new();
            Hazard_cg = new();
            Grant_cg = new();
            ApbState_cg = new();
            Reg_cg = new();
            Pstrb_cg = new();
            Time_cg = new();
            Pslverr_cg = new();
            Cmd_cg = new();
            Bank_cg = new();
            RowBit_cg = new();
            ColBit_cg = new();
            BankGap_cg = new();
            Turn_cg = new();
            Mrw_cg = new();
            Mpc_cg = new();
            InitState_cg = new();
            Training_cg = new();
            Refresh_cg = new();
            PhyDelay_cg = new();
            Reset_cg = new();
        endfunction:new

        // Creates the input ports and the register copy.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            axi_imp = new("axi_imp", this);
            apb_imp = new("apb_imp", this);
            regs = new();
        endfunction:build_phase

        // Samples the pins of the three ports on their own clocks.
        virtual task run_phase (uvm_phase phase);
            super.run_phase(phase);
            fork
                forever
                begin
                    @(axi_vif.pck);
                    axi_clock();
                end
                apb_clock();
                forever
                begin
                    @(phy_vif.pck);
                    phy_clock();
                end
            join
        endtask:run_phase

        // Follows the reads in progress and the answer of the PHY on each controller clock.
        function void phy_clock ();
            if (phy_vif.rst !== 1'b1)
                return;
            credits_was = int'(ddr5_credits);
            if (phy_vif.pck.DfiRdValid === 1'b1)
                answer_phase = 1;
            else if (answer_phase == 1)
                answer_phase = 2;
        endfunction:phy_clock

        // Samples the APB operating state on each APB clock and at the reset.
        task apb_clock ();
            int prev;
            int state;
            int gap_len;
            int prev_write;
            bit was_reset;
            prev = 0;
            gap_len = 0;
            prev_write = -1;
            forever
            begin
                @(apb_vif.pck);
                if (apb_vif.pck.PResetn !== 1'b1)
                begin
                    if (!was_reset)
                        ApbState_cg.sample(prev, prev, -1, -1, -1, 1, int'(phy_vif.ApbOther));
                    was_reset = 1;
                    prev = 0;
                    gap_len = 0;
                    prev_write = -1;
                    continue;
                end
                was_reset = 0;
                state = (apb_vif.pck.PSel !== 1'b1) ? 0 : (apb_vif.pck.PEnable === 1'b1 ? 2 : 1);
                ApbState_cg.sample(prev, state, int'(apb_vif.pck.PWrite), state == 1 ? gap_len : -1, prev_write, 0, int'(phy_vif.ApbOther));
                if (state == 0)
                    gap_len++;
                else
                    gap_len = 0;
                if (state == 2)
                    prev_write = int'(apb_vif.pck.PWrite);
                prev = state;
            end
        endtask:apb_clock

        // Samples the handshakes, the order of write address and data, and the grants of the request queue.
        function void axi_clock ();
            bit v [5];
            bit r [5];
            int order;
            int delay;
            int pos;
            axi_now++;
            if (axi_vif.pck.rst !== 1'b1)
            begin
                foreach (ch_wait[i])
                begin
                    ch_wait[i] = 0;
                    ch_ready_was[i] = 0;
                end
                w_beat = 0;
                r_beat = 0;
                aw_at.delete();
                aw_len.delete();
                aw_idle.delete();
                w_at.delete();
                writes_open = 0;
                reads_open = 0;
                rlast_seen = 0;
                ready_at = -1;
                push_seen = 0;
                both_count = 0;
                return;
            end
            v[CH_AW] = (axi_vif.pck.MAWValid === 1'b1);
            r[CH_AW] = (axi_vif.pck.MAWReady === 1'b1);
            v[CH_W] = (axi_vif.pck.MWValid === 1'b1);
            r[CH_W] = (axi_vif.pck.MWReady === 1'b1);
            v[CH_B] = (axi_vif.pck.MBValid === 1'b1);
            r[CH_B] = (axi_vif.pck.MBReady === 1'b1);
            v[CH_AR] = (axi_vif.pck.MARValid === 1'b1);
            r[CH_AR] = (axi_vif.pck.MARReady === 1'b1);
            v[CH_R] = (axi_vif.pck.MRRValid === 1'b1);
            r[CH_R] = (axi_vif.pck.MRReady === 1'b1);
            if (v[CH_AW] && ch_wait[CH_AW] == 0)
            begin
                aw_at.push_back(axi_now);
                aw_len.push_back(int'(axi_vif.pck.MAWLen));
                aw_idle.push_back(writes_open == 0);
            end
            if (v[CH_W] && ch_wait[CH_W] == 0 && w_beat == 0)
                w_at.push_back(axi_now);
            while (aw_at.size() != 0 && w_at.size() != 0)
            begin
                order = (w_at[0] < aw_at[0]) ? 0 : (w_at[0] == aw_at[0] ? 1 : 2);
                WOrder_cg.sample(order, aw_len.pop_front(), int'(aw_idle.pop_front()));
                void'(aw_at.pop_front());
                void'(w_at.pop_front());
            end
            for (int c = 0; c < 5; c++)
            begin
                order = -1;
                delay = -1;
                pos = -1;
                ch_state[c] = int'({v[c], r[c]});
                if (v[c] && r[c])
                begin
                    order = (ch_wait[c] != 0) ? 2 : (ch_ready_was[c] ? 0 : 1);
                    delay = ch_wait[c];
                    ch_wait[c] = 0;
                    if (c == CH_W)
                    begin
                        pos = (w_beat == 0) ? 0 : (axi_vif.pck.MWLast === 1'b1 ? 2 : 1);
                        w_beat = (axi_vif.pck.MWLast === 1'b1) ? 0 : w_beat + 1;
                    end
                    if (c == CH_R)
                    begin
                        pos = (r_beat == 0) ? 0 : (axi_vif.pck.MRRLast === 1'b1 ? 2 : 1);
                        r_beat = (axi_vif.pck.MRRLast === 1'b1) ? 0 : r_beat + 1;
                    end
                end
                else if (v[c])
                begin
                    ch_wait[c]++;
                    if (c == CH_W)
                        pos = (w_beat == 0) ? 0 : (axi_vif.pck.MWLast === 1'b1 ? 2 : 1);
                    if (c == CH_R)
                        pos = (r_beat == 0) ? 0 : (axi_vif.pck.MRRLast === 1'b1 ? 2 : 1);
                end
                ch_ready_was[c] = r[c] && !v[c];
                Handshake_cg.sample(c, ch_state[c], order, delay, pos, (c == CH_R && !v[c] && reads_open == 0) ? int'(rlast_seen) : -1);
            end
            if (v[CH_AW] && r[CH_AW])
                writes_open++;
            if (v[CH_B] && r[CH_B])
                writes_open--;
            if (v[CH_AR] && r[CH_AR])
                reads_open++;
            if (v[CH_R] && r[CH_R] && axi_vif.pck.MRRLast === 1'b1)
            begin
                reads_open--;
                rlast_seen = 1;
            end
            if (ddr5_req_full)
            begin
                full_seen = 1;
                full_since_push = 1;
            end
            grants();
        endfunction:axi_clock

        // Samples each new entry of the request queue while a read and a write wait.
        function void grants ();
            bit alternate;
            if (ddr5_push_log.size() < push_seen)
                push_seen = 0;
            while (push_seen < ddr5_push_log.size())
            begin
                alternate = (ddr5_push_log[push_seen] != last_grant);
                both_count = (writes_open > 0 && reads_open > 0) ? both_count + 1 : 0;
                last_grant = ddr5_push_log[push_seen];
                Grant_cg.sample(both_count, int'(alternate), int'(ddr5_axi_mhz), int'(full_since_push), int'(ddr5_req_empty));
                full_since_push = 0;
                push_seen++;
            end
        endfunction:grants

        // Samples one item of the command and data port.
        virtual function void write (ddr5_item t);
            // Selects the kind of the observed event.
            case (t.kind)
                DI_CMD:   command(t);
                DI_TRAIN: training(t);
                DI_WORDS:
                begin
                    for (int i = 0; i < 32; i++)
                    begin
                        Mask_cg.sample(i, int'(t.mask[i]), int'(t.mask == '1));
                    end
                end
                DI_RESET: on_reset();
                default:  return;
            endcase
        endfunction:write

        // Samples the state that the reset cuts off, then forgets it.
        function void on_reset ();
            for (int c = 0; c < 5; c++)
            begin
                Reset_cg.sample(c, ch_state[c], init_code, prev_cmd, credits_was, answer_phase, int'(phy_vif.StopClocks));
            end
            init_code = 0;
            InitState_cg.sample(0, -1, -1, -1, -1);
            regs.reset();
            txn_state.delete();
            block_done.delete();
            block_resp.delete();
            block_write.delete();
            block_partial.delete();
            block_id.delete();
            block_end.delete();
            prev_cmd = -1;
            prev_col = -1;
            act_cyc = -1;
            act_stream = 0;
            t_act.delete();
            t_col.delete();
            col_kind.delete();
            col_partial.delete();
            bank_row.delete();
            t_dll = -1;
            next_due = -1;
            saw_rd = 0;
            saw_wr = 0;
            cmd_hist.delete();
            cyc_hist.delete();
            credits_was = 0;
            answer_phase = 0;
            first_cmd = 1;
        endfunction:on_reset

        // Samples one device command against the command before it.
        function void command (ddr5_item t);
            Cmd_cg.sample(int'(t.cmd), prev_cmd, int'(prev_cmd >= 0 && t.cyc - prev_cyc == 1));
            if (prev_cmd == int'(DDR5_MRW))
                Mrw_cg.sample(prev_mra, int'(t.cmd));
            if (prev_cmd == int'(DDR5_MPC))
                Mpc_cg.sample(prev_op, int'(t.cmd), int'(regs.val[R_TZQCAL] > 401));
            if (first_cmd)
            begin
                InitState_cg.sample(init_code, -1, int'(regs.val[R_TXPR] > 119), -1, -1);
                times();
            end
            first_cmd = 0;
            // Selects the samples of the command.
            case (t.cmd)
                DDR5_ACT: activate(t);
                DDR5_RD, DDR5_WR: column(t);
                DDR5_REF: refresh(t);
                DDR5_MRW: prev_mra = int'(t.mra);
                DDR5_MPC:
                begin
                    prev_op = int'(t.op);
                    if (t.op == 8'h02)
                        t_dll = t.cyc;
                end
                default: return;
            endcase
            prev_cmd = int'(t.cmd);
            prev_cyc = t.cyc;
            cmd_hist.push_back(int'(t.cmd));
            cyc_hist.push_back(t.cyc);
            if (cmd_hist.size() > 8)
            begin
                void'(cmd_hist.pop_front());
                void'(cyc_hist.pop_front());
            end
        endfunction:command

        // Samples for each timing register whether it holds its reset value or a larger one.
        function void times ();
            int larger;
            for (int i = 3; i < R_COUNT; i++)
            begin
                larger = -1;
                if (regs.val[R_ALL[i]] == 32'(R_RESET[i]))
                    larger = 0;
                else if (regs.val[R_ALL[i]] > 32'(R_RESET[i]))
                    larger = 1;
                Time_cg.sample(int'(R_ALL[i]), larger);
            end
        endfunction:times

        // Samples the bank, row bits, same bank gap and the distance to the ACT before.
        function void activate (ddr5_item t);
            int unsigned b;
            int kind;
            int relation;
            longint earliest;
            longint other;
            b = {t.bg, t.ba};
            times();
            Bank_cg.sample(int'(b), -1, 0);
            for (int i = 0; i < 16; i++)
            begin
                RowBit_cg.sample(i, int'(t.row[i]));
            end
            kind = -1;
            earliest = 0;
            if (t_col.exists(b))
            begin
                kind = col_kind[b];
                earliest = t_act[b] + longint'(regs.val[R_TRC]);
                other = t_col[b] + longint'(regs.val[kind == 1 ? R_TWRA : R_TRDA]);
                if (other > earliest)
                    earliest = other;
            end
            relation = -1;
            if (act_cyc >= 0)
                relation = (4'(b) != act_bank) ? 2 : (bank_row[b] == t.row ? 0 : 1);
            BankGap_cg.sample(kind, int'(t.cyc - earliest), kind == 1 ? int'(col_partial[b]) : 0, relation);
            if (act_cyc >= 0)
            begin
                act_stream = (t.cyc - act_cyc <= TURN_ACT_ACT) ? act_stream + 1 : 1;
                relation = (4'(b) == act_bank) ? 0 : (t.bg == act_bank[3:2] ? 1 : 2);
                Turn_cg.sample(-1, 0, 0, relation, int'(t.cyc - act_cyc), act_stream);
            end
            else
                act_stream = 1;
            act_cyc = t.cyc;
            act_bank = 4'(b);
            t_act[b] = t.cyc;
            bank_row[b] = t.row;
        endfunction:activate

        // Samples the column bits, the pair with the column command before and the PHY delay of a READ.
        function void column (ddr5_item t);
            int unsigned b;
            int kind;
            int pair;
            int relation;
            b = {t.bg, t.ba};
            kind = (t.cmd == DDR5_RD) ? 0 : (t.wr_p ? 1 : 2);
            for (int i = 0; i < 6; i++)
            begin
                ColBit_cg.sample(i, int'(t.col[i]), kind);
            end
            if (prev_col >= 0)
            begin
                pair = prev_col * 2 + int'(t.cmd == DDR5_WR);
                relation = (4'(b) == col_bank) ? 0 : (t.bg == col_bank[3:2] ? 1 : 2);
                Turn_cg.sample(pair, relation, int'(kind == 2), -1, int'(t.cyc - col_cyc), 0);
            end
            prev_col = int'(t.cmd == DDR5_WR);
            col_cyc = t.cyc;
            col_bank = 4'(b);
            t_col[b] = t.cyc;
            col_kind[b] = prev_col;
            col_partial[b] = (kind == 2);
            if (t.cmd == DDR5_WR)
                saw_wr = 1;
            else
            begin
                saw_rd = 1;
                answer_phase = 0;
                PhyDelay_cg.sample(int'(phy_vif.RdDelay), int'(phy_vif.RdDelayRandom), int'(phy_vif.RdWordGap), int'(ddr5_credits));
            end
        endfunction:column

        // Samples the refresh against the time at which it became due.
        function void refresh (ddr5_item t);
            int sched;
            int delay;
            longint period;
            period = longint'(regs.val[R_TREFI]) * (regs.val[R_REFRESH][0] ? 2 : 1);
            sched = -1;
            delay = 0;
            if (next_due >= 0)
            begin
                delay = int'(t.cyc - next_due);
                sched = 0;
                foreach (cyc_hist[i])
                begin
                    if (cyc_hist[i] <= next_due)
                    begin
                        if (next_due - cyc_hist[i] > 20 || cmd_hist[i] == int'(DDR5_REF))
                            sched = 0;
                        else
                            sched = (cmd_hist[i] == int'(DDR5_ACT)) ? 1 : (cmd_hist[i] == int'(DDR5_RD) ? 2 : (cmd_hist[i] == int'(DDR5_WR) ? 3 : 0));
                    end
                end
                next_due += period;
            end
            else
                next_due = t.cyc + period;
            Refresh_cg.sample(int'(regs.val[R_REFRESH][0]), sched, delay, int'({saw_wr, saw_rd}), -1, int'(ch_state[CH_R] == 2));
            PhyDelay_cg.sample(int'(phy_vif.RdDelay), int'(phy_vif.RdDelayRandom), int'(phy_vif.RdWordGap), int'(ddr5_credits));
            saw_rd = 0;
            saw_wr = 0;
        endfunction:refresh

        // Samples each finished training stage and the DLL lock distance of the stage 2 request.
        function void training (ddr5_item t);
            int s;
            s = int'(t.train_stage);
            if (t.train_req && t.train_done)
                Training_cg.sample(s, int'(phy_vif.TrainDelay[s]), int'(phy_vif.TrainFall[s]), int'(phy_vif.TrainLast), 0);
            else if (t.train_req && t.train_stage && t_dll >= 0)
                InitState_cg.sample(init_code, -1, -1, int'(t.cyc - t_dll - longint'(regs.val[R_TDLLK])), -1);
        endfunction:training

        // Returns the class of an ID: zero, all ones, one bit set or another value.
        function int id_kind (bit [AXI_IDW-1:0] id);
            if (id == 0)
                return 0;
            if (int'(id) == (1 << ddr5_id_width) - 1)
                return 1;
            return $countones(id) == 1 ? 2 : 3;
        endfunction:id_kind

        // Samples one event of an AXI access.
        virtual function void write_caxi (axi_item t);
            // Selects the step of the access.
            case (t.ev)
                AXI_ADDR:
                begin
                    txn_state[t.uid] = init_code;
                    InitState_cg.sample(init_code, int'(t.write), -1, -1, ready_at >= 0 ? int'(axi_now - ready_at) - 1 : -1);
                    if (ready_at >= 0 && axi_now > ready_at)
                        ready_at = -2;
                    address(t);
                end
                AXI_RESP:
                begin
                    block_resp[{1'b1, t.addr[30:5]}] = axi_now;
                    write_blocks(t);
                end
                default: finished(t);
            endcase
        endfunction:write_caxi

        // Pairs a new access with the last write and the last read of its 32-byte block.
        function void address (axi_item t);
            bit [26:0] key;
            int distance;
            int acceptance;
            for (int w = 0; w < 2; w++)
            begin
                key = {1'(w), t.addr[30:5]};
                if (block_done.exists(key))
                begin
                    distance = block_done[key] ? int'(axi_now - block_end[key]) : -1;
                    acceptance = -1;
                    if (w == 1 && !t.write)
                    begin
                        if (block_done[key])
                            acceptance = 2;
                        else if (block_resp.exists(key))
                            acceptance = (block_resp[key] == axi_now) ? 0 : 1;
                    end
                    Hazard_cg.sample(w * 2 + int'(t.write), int'(block_id[key] == t.id), distance, acceptance, int'(block_partial[key]));
                end
            end
            key = {t.write, t.addr[30:5]};
            block_done[key] = 0;
            block_resp.delete(key);
            block_id[key] = t.id;
            block_partial[key] = 0;
        endfunction:address

        // Samples the blocks of a write at its response: strobes of each block and the number of blocks.
        function void write_blocks (axi_item t);
            bit [31:0] mask [bit [25:0]];
            bit [31:0] a;
            int lane;
            int writes;
            if (int'(t.burst) == 3 || int'(t.size) > $clog2(AXI_DB))
                return;
            for (int n = 0; n < t.wstrb.size() && n <= t.len; n++)
            begin
                a = 32'(t.beat_addr(n));
                lane = int'(a % 32) - int'(a % AXI_DB);
                if (!mask.exists(a[30:5]))
                    mask[a[30:5]] = '0;
                mask[a[30:5]] |= 32'(t.wstrb[n]) << lane;
            end
            writes = 0;
            foreach (mask[k])
            begin
                Block_cg.sample($countones(mask[k]), -1, int'(t.burst), int'(full_seen), -1);
                if (mask[k] != '0)
                    writes++;
                if (mask[k] != '1)
                    block_partial[{1'b1, k}] = 1;
            end
            Block_cg.sample(-1, mask.num(), int'(t.burst), int'(full_seen), writes);
            full_seen = 0;
        endfunction:write_blocks

        // Samples the shape, ID, response and strobes of a finished access.
        function void finished (axi_item t);
            int dir;
            int burst;
            int size;
            int bytes;
            int lane;
            int cause;
            int resp;
            int lo;
            int hi;
            bit [31:0] a;
            bit legal;
            bit [26:0] key;
            dir = int'(t.write);
            burst = int'(t.burst);
            size = int'(t.size);
            bytes = 1 << size;
            legal = (burst != 3 && size <= $clog2(AXI_DB));
            resp = (t.resp.size() != 0) ? int'(t.resp[0]) : 0;
            cause = (burst == 3) ? 1 : (size > $clog2(AXI_DB) ? 2 : (resp != 0 ? 3 : 0));
            key = {t.write, t.addr[30:5]};
            block_done[key] = 1;
            block_end[key] = axi_now;
            Burst_cg.sample(burst, dir, int'(t.addr % bytes == 0), size);
            Id_cg.sample(id_kind(t.id), dir, int'(ddr5_id_width));
            Resp_cg.sample(resp, cause, dir, txn_state.exists(t.uid) ? txn_state[t.uid] : 0, int'(t.len), size);
            Bank_cg.sample(-1, int'(t.addr[31]), dir);
            if (t.write && ch_state[CH_R] == 2)
                Refresh_cg.sample(int'(regs.val[R_REFRESH][0]), -1, 0, -1, -1, 2);
            if (!legal)
                return;
            lane = int'(t.addr % AXI_DB);
            if (!t.write)
                Size_cg.sample(size, lane, dir, write_size.exists(t.addr[30:5]) ? write_size[t.addr[30:5]] : -1, int'(size < $clog2(AXI_DB)), burst,
                               int'(t.len));
            else
            begin
                write_size[t.addr[30:5]] = size;
                Size_cg.sample(size, lane, dir, -1, int'(size < $clog2(AXI_DB)), burst, int'(t.len));
            end
            Len_cg.sample(dir, burst, size, int'(t.len));
            a = 32'(t.addr);
            hi = int'((a % 4096) - (a % bytes)) + (burst == 1 ? (int'(t.len) + 1) * bytes : bytes) - 1;
            Page_cg.sample(int'(a[11:0] == 0), int'(hi == 4095), dir);
            foreach (t.wstrb[n])
            begin
                int kind;
                int inactive;
                bit [AXI_DB-1:0] lanes;
                a = 32'(t.beat_addr(n));
                lo = int'(a % AXI_DB);
                hi = int'((a - a % bytes) + bytes - 1 - (a - a % AXI_DB));
                lanes = '0;
                for (int l = lo; l <= hi; l++)
                begin
                    lanes[l] = 1'b1;
                end
                inactive = -1;
                if (lanes != '1 && n < t.wdata.size())
                begin
                    inactive = 0;
                    for (int l = 0; l < AXI_DB; l++)
                    begin
                        if (!lanes[l] && t.wdata[n][8*l +: 8] != 0)
                            inactive = 1;
                    end
                end
                if (t.wstrb[n] == 0)
                    kind = 0;
                else if (t.wstrb[n] == lanes)
                    kind = 3;
                else
                    kind = ($countones(t.wstrb[n]) == 1) ? 1 : 2;
                Strobe_cg.sample(kind, n == 0 ? 0 : (n == int'(t.len) ? 2 : 1), inactive, size);
            end
        endfunction:finished

        // Samples one register transfer, the status code it shows and a change of the refresh rate.
        virtual function void write_capb (apb_item t);
            bit [11:0] a;
            bit [31:0] rdata;
            bit err;
            bit started;
            bit was_slow;
            int cause;
            longint period;
            a = t.PAddr[11:0];
            started = regs.started();
            was_slow = regs.val[R_REFRESH][0];
            if (a[1:0] != 0)
                cause = 4;
            else if (!regs.val.exists(a))
                cause = 3;
            else if (t.PWrite && a == R_STATUS)
                cause = 2;
            else
                cause = (t.PWrite && started && a != R_REFRESH) ? 1 : 0;
            Pslverr_cg.sample(cause, int'(t.PWrite));
            Reg_cg.sample(int'(a), int'(t.PWrite), int'(started));
            if (t.PWrite)
                Pstrb_cg.sample(int'(a), int'(t.PStrb));
            regs.access(t.PWrite, a, t.PWData, t.PStrb, err, rdata);
            if (regs.val[R_REFRESH][0] != was_slow && next_due >= 0)
            begin
                period = longint'(regs.val[R_TREFI]) * (was_slow ? 2 : 1);
                Refresh_cg.sample(int'(regs.val[R_REFRESH][0]), -1, 0, -1, (was_slow ? 0 : 2) + int'(next_due - ddr5_cycle() < period / 2), 0);
                next_due += longint'(regs.val[R_TREFI]) * (was_slow ? -1 : 1);
            end
            if (!t.PWrite && a == R_STATUS)
            begin
                init_code = int'(t.PRData[7:4]);
                InitState_cg.sample(init_code, -1, -1, -1, -1);
                if (init_code == 11 && ready_at == -1)
                    ready_at = axi_now;
                if (init_code == 6 && phy_vif.TrainHang[0])
                    Training_cg.sample(0, 0, 0, 0, 1);
                if (init_code == 9 && phy_vif.TrainHang[1])
                    Training_cg.sample(1, 0, 0, 0, 1);
            end
        endfunction:write_capb

    endclass:ddr5_subscriber

endpackage:ddr5_subscriber_pkg
