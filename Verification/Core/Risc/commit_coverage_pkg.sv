// Used by commit_checker: one set of bins for the core bench and the SoC bench, whose checkers differ in parameters.
package commit_coverage_pkg;

    typedef enum logic [2:0] {IRQ_MIE_OFF, IRQ_XIE_OFF, IRQ_HELD_IN_M, IRQ_LOST, IRQ_TAKEN} irq_outcome_e;

    covergroup trap_cg with function sample(logic [1:0] mode, int code, bit to_s);
        type_option.merge_instances = 1;
        cp_mode: coverpoint mode {bins u = {0}; bins s = {1}; bins m = {3}; illegal_bins reserved = {2};}
        cp_cause: coverpoint code
        {
            bins cause[] = {[1:9], [11:13], 15};
            illegal_bins never = default;
        }
        cp_to_s: coverpoint to_s;
        mode_cause_target_cx: cross cp_mode, cp_cause, cp_to_s
        {
            illegal_bins m_to_s      = binsof(cp_mode.m) && binsof(cp_to_s) intersect {1};
            illegal_bins ecall_u     = binsof(cp_cause) intersect {8} && !binsof(cp_mode.u);
            illegal_bins ecall_s     = binsof(cp_cause) intersect {9} && !binsof(cp_mode.s);
            illegal_bins ecall_m     = binsof(cp_cause) intersect {11} && !binsof(cp_mode.m);
            illegal_bins m_fetch_pf  = binsof(cp_cause) intersect {12} && binsof(cp_mode.m);
        }
    endgroup

    covergroup irq_cg with function sample(int code, logic [1:0] mode, bit deleg, bit enable, irq_outcome_e outcome);
        type_option.merge_instances = 1;
        cp_source: coverpoint code {bins source[] = {1, 3, 5, 7, 9, 11};}
        cp_mode: coverpoint mode {bins u = {0}; bins s = {1}; bins m = {3};}
        cp_deleg: coverpoint deleg;
        cp_enable: coverpoint enable;
        cp_outcome: coverpoint outcome;
        source_mode_deleg_outcome_cx: cross cp_source, cp_mode, cp_deleg, cp_outcome
        {
            illegal_bins m_source    = binsof(cp_source) intersect {3, 7, 11} && binsof(cp_deleg) intersect {1};
            illegal_bins xie_off_m   = binsof(cp_outcome) intersect {IRQ_XIE_OFF} && binsof(cp_deleg) intersect {0} && !binsof(cp_mode.m);
            illegal_bins xie_off_s   = binsof(cp_outcome) intersect {IRQ_XIE_OFF} && binsof(cp_deleg) intersect {1} && !binsof(cp_mode.s);
            illegal_bins held        = binsof(cp_outcome) intersect {IRQ_HELD_IN_M} && (binsof(cp_deleg) intersect {0} || !binsof(cp_mode.m));
            illegal_bins s_in_m      = binsof(cp_outcome) intersect {IRQ_LOST, IRQ_TAKEN} && binsof(cp_deleg) intersect {1} && binsof(cp_mode.m);
            illegal_bins mei_first   = binsof(cp_outcome) intersect {IRQ_LOST} && binsof(cp_source) intersect {11};
        }
        taken_enable_cx: cross cp_mode, cp_deleg, cp_enable iff (outcome == IRQ_TAKEN)
        {
            illegal_bins s_in_m      = binsof(cp_deleg) intersect {1} && binsof(cp_mode.m);
            illegal_bins m_masked    = binsof(cp_deleg) intersect {0} && binsof(cp_mode.m) && binsof(cp_enable) intersect {0};
            illegal_bins s_masked    = binsof(cp_deleg) intersect {1} && binsof(cp_mode.s) && binsof(cp_enable) intersect {0};
        }
    endgroup

    covergroup time_cg with function sample(logic [63:0] last, logic [63:0] now);
        type_option.merge_instances = 1;
        cp_step: coverpoint now - last {bins same = {0}; bins low = {[64'd1:64'd15]}; bins high = {[64'd16:64'hFFFF_FFFF]};}
        cp_high_roll: coverpoint now[63:32] != last[63:32];
    endgroup

endpackage:commit_coverage_pkg
