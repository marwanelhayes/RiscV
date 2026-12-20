// Used by flp_env_pkg.
package flp_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import flp_item_pkg::*;
    import shared_pkg::*;
    import flp_ref_pkg::*;

    typedef enum logic [2:0] {FP_PZERO, FP_NZERO, FP_SUBNORMAL, FP_NORMAL, FP_PINF, FP_NINF, FP_SNAN, FP_QNAN} fp_class_t;

    typedef enum logic [1:0] {TN_OTHER, TN_SUB_EXACT, TN_SUB_UF, TN_MINNORM_NX} tiny_class_t;

    typedef enum logic [2:0] {BD_OTHER, BD_P2_31, BD_N2_31, BD_P2_63, BD_N2_63, BD_P2_32, BD_P2_64} bound_class_t;

    typedef enum logic [2:0] {FSD_NORMAL, FSD_SUBNORMAL, FSD_ZERO, FSD_INF, FSD_OVERFLOW, FSD_NAN} fsd_class_t;

    typedef enum logic [3:0] {DG_NONE, DG_ARITH, DG_SQRT, DG_FMA, DG_MINMAX, DG_CMP, DG_SGNJ, DG_CLASS, DG_CVT_INT, DG_CVT_SD} dgrp_t;

    // Used by flp_env_pkg.
    class flp_subscriber extends uvm_subscriber #(flp_item);

        `uvm_component_param_utils(flp_subscriber)

        flp_item     sub_item;
        flp_t        src_f;
        fp_class_t   ina_class;
        fp_class_t   inb_class;
        fp_class_t   inc_class;
        tiny_class_t tiny_class;
        bound_class_t bound_class;
        fsd_class_t  fsd_class;
        dgrp_t       dgrp;
        bit          a_boxed;
        bit          b_boxed;
        bit          c_boxed;
        logic [63:0] int_a64;
        bit          is_arith;

        // Classify a value of format f by its fields
        function automatic fp_class_t classify(input flp_t f, input logic [63:0] v);
            logic [63:0] ex;
            logic [63:0] frac;
            bit          sign;
            ex   = (v >> fp_fbits(f)) & fp_ones(f);
            frac = v & ((64'd1 << fp_fbits(f)) - 64'd1);
            sign = v[fp_ebits(f) + fp_fbits(f)];
            if(ex == 0 && frac == 0)
                classify = sign ? FP_NZERO : FP_PZERO;
            else if(ex == 0)
                classify = FP_SUBNORMAL;
            else if(ex == fp_ones(f) && frac == 0)
                classify = sign ? FP_NINF : FP_PINF;
            else if(ex == fp_ones(f))
                classify = frac[fp_fbits(f)-1] ? FP_QNAN : FP_SNAN;
            else
                classify = FP_NORMAL;
        endfunction

        covergroup cvr_grp();

            operation_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S,
                             FSGNJX_S, FMIN_S, FMAX_S, FCVT_W_S, FCVT_WU_S, FMV_X_S,
                             FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                             FMV_S_X, NOOPERATION, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S, FCVT_S_D, FCVT_D_S};
                bins op64[] = {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU} with (FINAL_DATA_WIDTH == 64);
            }

            round_mode_cg: coverpoint sub_item.round_mode iff(sub_item.rst)
            {
                bins rne = {RNE};
                bins rtz = {RTZ};
                bins rdn = {RDN};
                bins rup = {RUP};
                bins rmm = {RMM};
                bins dyn = {DYN};
            }

            InA_class_cg: coverpoint ina_class iff(sub_item.rst)
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }
            InB_class_cg: coverpoint inb_class iff(sub_item.rst)
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }
            InC_class_cg: coverpoint inc_class iff(sub_item.rst)
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }

            held_cg: coverpoint sub_item.held iff(sub_item.rst) { bins none = {0}; bins one = {1}; bins several = {[2:$]}; }

            NV_cg: coverpoint sub_item.Fflags.NV iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            DZ_cg: coverpoint sub_item.Fflags.DZ iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            OF_cg: coverpoint sub_item.Fflags.OF iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            UF_cg: coverpoint sub_item.Fflags.UF iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            NX_cg: coverpoint sub_item.Fflags.NX iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            fma_op_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins fmadd = {FMADD_S}; bins fmsub = {FMSUB_S}; bins fnmsub = {FNMSUB_S}; bins fnmadd = {FNMADD_S};
            }

            fcvt_op_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins w  = {FCVT_W_S};
                bins wu = {FCVT_WU_S};
                bins l  = {FCVT_L_S}  with (FINAL_DATA_WIDTH == 64);
                bins lu = {FCVT_LU_S} with (FINAL_DATA_WIDTH == 64);
            }
            fcvt_bound_cg: coverpoint bound_class iff(sub_item.rst && (sub_item.operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S}))
            {
                bins p2_31 = {BD_P2_31};
                bins n2_31 = {BD_N2_31};
                bins p2_63 = {BD_P2_63};
                bins n2_63 = {BD_N2_63};
                bins p2_32 = {BD_P2_32};
                bins p2_64 = {BD_P2_64};
            }

            i2f_op_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins w  = {FCVT_S_W};
                bins wu = {FCVT_S_WU};
                bins l  = {FCVT_S_L}  with (FINAL_DATA_WIDTH == 64);
                bins lu = {FCVT_S_LU} with (FINAL_DATA_WIDTH == 64);
            }
            int_bound_cg: coverpoint int_a64 iff(sub_item.rst && (sub_item.operation inside {FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU}))
            {
                bins zero      = {64'h0};
                bins one       = {64'h1};
                bins i32_max   = {64'h000000007FFFFFFF};
                bins i32_min   = {64'h0000000080000000};
                bins u32_max   = {64'h00000000FFFFFFFF};
                bins u32_wrap  = {64'h0000000100000000}         with (FINAL_DATA_WIDTH == 64);
                bins i64_max   = {64'h7FFFFFFFFFFFFFFF}         with (FINAL_DATA_WIDTH == 64);
                bins i64_min   = {64'h8000000000000000}         with (FINAL_DATA_WIDTH == 64);
                bins u64_max   = {64'hFFFFFFFFFFFFFFFF}         with (FINAL_DATA_WIDTH == 64);
            }

            fmt_cg: coverpoint sub_item.Fmt iff(sub_item.rst)
            {
                bins sgl = {SINGLE};
                bins dbl = {DOUBLE};
            }
            fmt_mv_cg: coverpoint sub_item.Fmt iff(sub_item.rst && (sub_item.operation inside {FMV_X_S, FMV_S_X}))
            {
                bins sgl = {SINGLE};
                bins dbl = {DOUBLE} with (FINAL_DATA_WIDTH == 64);
            }
            mv_op_cg: coverpoint sub_item.operation iff(sub_item.rst && (sub_item.operation inside {FMV_X_S, FMV_S_X}))
            {
                bins fmv_x = {FMV_X_S};
                bins fmv_i = {FMV_S_X};
            }

            opA_box_cg: coverpoint sub_item.operation iff(sub_item.rst && src_f == SINGLE && unboxes_a(sub_item.operation))
            {
                bins a_op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                               FCVT_W_S, FCVT_WU_S, FEQ_S, FLT_S, FLE_S, FCLASS_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S, FCVT_D_S};
                bins a_op64[] = {FCVT_L_S, FCVT_LU_S} with (FINAL_DATA_WIDTH == 64);
            }
            opB_box_cg: coverpoint sub_item.operation iff(sub_item.rst && sub_item.Fmt == SINGLE && reads_fpr_b(sub_item.operation))
            {
                bins b_op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                               FEQ_S, FLT_S, FLE_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
            }
            opC_box_cg: coverpoint sub_item.operation iff(sub_item.rst && sub_item.Fmt == SINGLE && reads_fpr_c(sub_item.operation))
            {
                bins c_op[] = {FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
            }
            boxA_cg: coverpoint a_boxed iff(sub_item.rst && src_f == SINGLE && unboxes_a(sub_item.operation))
            {
                bins unboxed = {0}; bins boxed = {1};
            }
            boxB_cg: coverpoint b_boxed iff(sub_item.rst && sub_item.Fmt == SINGLE && reads_fpr_b(sub_item.operation))
            {
                bins unboxed = {0}; bins boxed = {1};
            }
            boxC_cg: coverpoint c_boxed iff(sub_item.rst && sub_item.Fmt == SINGLE && reads_fpr_c(sub_item.operation))
            {
                bins unboxed = {0}; bins boxed = {1};
            }
            fmvx_box_cg: coverpoint a_boxed iff(sub_item.rst && sub_item.Fmt == SINGLE && sub_item.operation == FMV_X_S)
            {
                bins unboxed = {0}; bins boxed = {1};
            }

            fsd_class_cg: coverpoint fsd_class iff(sub_item.rst && sub_item.operation == FCVT_S_D)
            {
                bins normal = {FSD_NORMAL}; bins subnormal = {FSD_SUBNORMAL}; bins zero = {FSD_ZERO};
                bins inf = {FSD_INF}; bins overflow = {FSD_OVERFLOW}; bins nan = {FSD_NAN};
            }
            fds_class_cg: coverpoint ina_class iff(sub_item.rst && sub_item.operation == FCVT_D_S)
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }

            dgrpA_cg: coverpoint dgrp iff(sub_item.rst && dgrp != DG_NONE)
            {
                bins arith = {DG_ARITH}; bins fsqrt = {DG_SQRT}; bins fma = {DG_FMA}; bins minmax = {DG_MINMAX};
                bins cmp = {DG_CMP}; bins sgnj = {DG_SGNJ}; bins fclass = {DG_CLASS}; bins cvt_int = {DG_CVT_INT};
                bins cvt_sd = {DG_CVT_SD};
            }
            dgrpB_cg: coverpoint dgrp iff(sub_item.rst && sub_item.Fmt == DOUBLE && reads_fpr_b(sub_item.operation))
            {
                bins arith = {DG_ARITH}; bins fma = {DG_FMA}; bins minmax = {DG_MINMAX};
                bins cmp = {DG_CMP}; bins sgnj = {DG_SGNJ};
            }
            dA_class_cg: coverpoint ina_class iff(sub_item.rst && src_f == DOUBLE && dgrp != DG_NONE)
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }
            dB_class_cg: coverpoint inb_class iff(sub_item.rst && sub_item.Fmt == DOUBLE && reads_fpr_b(sub_item.operation))
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }
            dC_class_cg: coverpoint inc_class iff(sub_item.rst && sub_item.Fmt == DOUBLE && reads_fpr_c(sub_item.operation))
            {
                bins pzero = {FP_PZERO}; bins nzero = {FP_NZERO}; bins subnormal = {FP_SUBNORMAL};
                bins normal = {FP_NORMAL}; bins pinf = {FP_PINF}; bins ninf = {FP_NINF};
                bins snan = {FP_SNAN}; bins qnan = {FP_QNAN};
            }
            dfma_op_cg: coverpoint sub_item.operation iff(sub_item.rst && sub_item.Fmt == DOUBLE && reads_fpr_c(sub_item.operation))
            {
                bins fmadd = {FMADD_S}; bins fmsub = {FMSUB_S}; bins fnmsub = {FNMSUB_S}; bins fnmadd = {FNMADD_S};
            }

            tiny_cg: coverpoint tiny_class iff(sub_item.rst && is_arith)
            {
                bins sub_exact   = {TN_SUB_EXACT};
                bins sub_uf      = {TN_SUB_UF};
                bins minnorm_nx  = {TN_MINNORM_NX};
                ignore_bins other = {TN_OTHER};
            }

            operation_x_round_cx: cross operation_cg, round_mode_cg;
            InA_x_InB_class_cx:   cross InA_class_cg, InB_class_cg;

            op_x_NV_cx: cross operation_cg, NV_cg
            {
                ignore_bins cannot = binsof(operation_cg) intersect {FSGNJ_S, FSGNJN_S, FSGNJX_S, FMV_X_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                                                                      FCVT_S_L, FCVT_S_LU, FMV_S_X, NOOPERATION} && binsof(NV_cg.hi);
            }
            op_x_DZ_cx: cross operation_cg, DZ_cg
            {
                ignore_bins cannot = !binsof(operation_cg) intersect {FDIV_S} && binsof(DZ_cg.hi);
            }
            op_x_OF_cx: cross operation_cg, OF_cg
            {
                ignore_bins cannot = !binsof(operation_cg) intersect {FADD_S, FSUB_S, FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S, FCVT_S_D}
                                     && binsof(OF_cg.hi);
            }
            op_x_UF_cx: cross operation_cg, UF_cg
            {
                ignore_bins cannot = !binsof(operation_cg) intersect {FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S, FCVT_S_D}
                                     && binsof(UF_cg.hi);
            }
            op_x_NX_cx: cross operation_cg, NX_cg
            {
                ignore_bins cannot = binsof(operation_cg) intersect {FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S, FMV_X_S, FEQ_S, FLT_S,
                                                                      FLE_S, FCLASS_S, FMV_S_X, FCVT_D_S, NOOPERATION} && binsof(NX_cg.hi);
            }

            fma_x_InA_cx: cross fma_op_cg, InA_class_cg;
            fma_x_InB_cx: cross fma_op_cg, InB_class_cg;
            fma_x_InC_cx: cross fma_op_cg, InC_class_cg;

            fcvt_bound_x_op_cx: cross fcvt_bound_cg, fcvt_op_cg;
            int_bound_x_op_cx:  cross int_bound_cg, i2f_op_cg;

            fcvt_bound_x_fmt_cx: cross fcvt_bound_cg, fmt_cg;
            int_bound_x_fmt_cx:  cross int_bound_cg, fmt_cg;
            tiny_x_fmt_cx:       cross tiny_cg, fmt_cg;

            operation_x_fmt_cx: cross operation_cg, fmt_cg
            {
                ignore_bins fcvt_s_d_fmt = binsof(operation_cg) intersect {FCVT_S_D} && binsof(fmt_cg.dbl);
                ignore_bins fcvt_d_s_fmt = binsof(operation_cg) intersect {FCVT_D_S} && binsof(fmt_cg.sgl);
                ignore_bins move_d       = binsof(operation_cg) intersect {FMV_X_S, FMV_S_X} && binsof(fmt_cg.dbl);
            }
            fmt_mv_x_op_cx: cross fmt_mv_cg, mv_op_cg;

            boxA_x_op_cx: cross boxA_cg, opA_box_cg;
            boxB_x_op_cx: cross boxB_cg, opB_box_cg;
            boxC_x_op_cx: cross boxC_cg, opC_box_cg;

            fsd_class_x_round_cx: cross fsd_class_cg, round_mode_cg;

            dgrp_x_A_class_cx: cross dgrpA_cg, dA_class_cg;
            dgrp_x_B_class_cx: cross dgrpB_cg, dB_class_cg;
            dfma_x_InA_cx: cross dfma_op_cg, dA_class_cg;
            dfma_x_InB_cx: cross dfma_op_cg, dB_class_cg;
            dfma_x_InC_cx: cross dfma_op_cg, dC_class_cg;

        endgroup:cvr_grp

        // Constructs the flp_subscriber component with its name and parent.
        function new (string name = "flp_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        // Classifies the operands and result of each FP operation and samples the coverage groups.
        virtual function void write (T t);
            logic [63:0] va, vb, vc, rv, rvs;
            flp_t        f;
            fp_class_t   rc;
            sub_item = t;
            f     = t.Fmt;
            src_f = src_fmt(t.operation, f);
            va = t.InA;
            vb = t.InB;
            vc = t.InC;
            if(src_f == SINGLE)
            begin
                if(t.operation == FMV_X_S)
                    va = 64'(t.InA[31:0]);
                else
                    va = 64'(nan_unbox(t.InA));
            end
            if(f == SINGLE)
            begin
                vb = 64'(nan_unbox(t.InB));
                vc = 64'(nan_unbox(t.InC));
            end
            ina_class = classify(src_f, va);
            inb_class = classify(f, vb);
            inc_class = classify(f, vc);
            a_boxed   = (t.InA[63:32] == 32'hFFFFFFFF);
            b_boxed   = (t.InB[63:32] == 32'hFFFFFFFF);
            c_boxed   = (t.InC[63:32] == 32'hFFFFFFFF);
            int_a64   = 64'(t.IntA);
            is_arith  = (t.operation inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S});

            bound_class = BD_OTHER;
            if(va == fp_pack(src_f, 1'b0, 64'(fp_bias(src_f) + 31), 64'd0))
                bound_class = BD_P2_31;
            else if(va == fp_pack(src_f, 1'b1, 64'(fp_bias(src_f) + 31), 64'd0))
                bound_class = BD_N2_31;
            else if(va == fp_pack(src_f, 1'b0, 64'(fp_bias(src_f) + 63), 64'd0))
                bound_class = BD_P2_63;
            else if(va == fp_pack(src_f, 1'b1, 64'(fp_bias(src_f) + 63), 64'd0))
                bound_class = BD_N2_63;
            else if(va == fp_pack(src_f, 1'b0, 64'(fp_bias(src_f) + 32), 64'd0))
                bound_class = BD_P2_32;
            else if(va == fp_pack(src_f, 1'b0, 64'(fp_bias(src_f) + 64), 64'd0))
                bound_class = BD_P2_64;

            rv = t.Result;
            if(f == SINGLE)
                rv = 64'(t.Result[31:0]);
            tiny_class = TN_OTHER;
            if(((rv >> fp_fbits(f)) & fp_ones(f)) == 0 && (rv & ((64'd1 << fp_fbits(f)) - 64'd1)) != 0)
            begin
                if(t.Fflags.UF)
                    tiny_class = TN_SUB_UF;
                else
                    tiny_class = TN_SUB_EXACT;
            end
            else if((rv & (fp_mask(f) >> 1)) == (64'd1 << fp_fbits(f)) && t.Fflags.NX && !t.Fflags.UF)
                tiny_class = TN_MINNORM_NX;

            rvs = 64'(t.Result[31:0]);
            rc  = classify(SINGLE, rvs);
            if(rc == FP_SNAN || rc == FP_QNAN)
                fsd_class = FSD_NAN;
            else if(t.Fflags.OF)
                fsd_class = FSD_OVERFLOW;
            else if(rc == FP_PINF || rc == FP_NINF)
                fsd_class = FSD_INF;
            else if(rc == FP_SUBNORMAL)
                fsd_class = FSD_SUBNORMAL;
            else if(rc == FP_PZERO || rc == FP_NZERO)
                fsd_class = FSD_ZERO;
            else
                fsd_class = FSD_NORMAL;

            dgrp = DG_NONE;
            if(src_f == DOUBLE)
            begin
                // Maps the FP operation to its datapath group for coverage.
                case(t.operation)
                    FADD_S, FSUB_S, FMUL_S, FDIV_S:          dgrp = DG_ARITH;
                    FSQRT_S:                                 dgrp = DG_SQRT;
                    FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S:    dgrp = DG_FMA;
                    FMIN_S, FMAX_S:                          dgrp = DG_MINMAX;
                    FEQ_S, FLT_S, FLE_S:                     dgrp = DG_CMP;
                    FSGNJ_S, FSGNJN_S, FSGNJX_S:             dgrp = DG_SGNJ;
                    FCLASS_S:                                dgrp = DG_CLASS;
                    FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S: dgrp = DG_CVT_INT;
                    FCVT_S_D:                                dgrp = DG_CVT_SD;
                    default: ;
                endcase
            end
            cvr_grp.sample();
        endfunction

    endclass:flp_subscriber

endpackage: flp_subscriber_pkg
