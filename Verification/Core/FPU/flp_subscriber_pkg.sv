// =============================================================================
// flp_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// FPU functional coverage: one covergroup sampled on every monitored item.
//
// Groups: op x rounding mode; op x each Fflags bit (flags an op cannot raise are
// ignore_bins, per Unpriv F); FMA sign variant x operand special class; FCVT
// float -> integer inputs at +-2^31, +-2^63, 2^32, 2^64 and integer -> float inputs
// at the 32/64-bit edges; results around 2^-126 (tininess after rounding).
// The L forms exist only for XLEN = 64: their bins carry `with (FINAL_DATA_WIDTH == 64)`.
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package flp_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import flp_item_pkg::*;
    import shared_pkg::*;

    // Operand class (Unpriv 20.3, 20.6, 20.9): signed zero and infinity, subnormal, normal, sNaN, qNaN
    typedef enum logic [2:0] {FP_PZERO, FP_NZERO, FP_SUBNORMAL, FP_NORMAL, FP_PINF, FP_NINF, FP_SNAN, FP_QNAN} fp_class_t;

    // Result position relative to the smallest normal 2^-126 (tininess is judged after rounding)
    typedef enum logic [1:0] {TN_OTHER, TN_SUB_EXACT, TN_SUB_UF, TN_MINNORM_NX} tiny_class_t;

    class flp_subscriber extends uvm_subscriber #(flp_item);

        `uvm_component_param_utils(flp_subscriber)

        flp_item     sub_item;
        fp_class_t   ina_class;
        fp_class_t   inb_class;
        fp_class_t   inc_class;
        tiny_class_t tiny_class;
        logic [63:0] int_a64;
        bit          is_arith;      // FPR-result operation that can round (tininess applies)

        // Classify a single-precision value by its fields
        function automatic fp_class_t classify(input logic [FINAL_FLP_WIDTH-1:0] v);
            logic [FINAL_FLP_EXP_BITS-1:0]  exp;
            logic [FINAL_FLP_FRAC_BITS-1:0] frac;
            exp  = v[FINAL_FLP_WIDTH-2 -: FINAL_FLP_EXP_BITS];
            frac = v[FINAL_FLP_FRAC_BITS-1:0];
            if(exp == 0 && frac == 0)
                classify = v[FINAL_FLP_WIDTH-1] ? FP_NZERO : FP_PZERO;
            else if(exp == 0)
                classify = FP_SUBNORMAL;
            else if(&exp && frac == 0)
                classify = v[FINAL_FLP_WIDTH-1] ? FP_NINF : FP_PINF;
            else if(&exp)
                classify = frac[FINAL_FLP_FRAC_BITS-1] ? FP_QNAN : FP_SNAN;
            else
                classify = FP_NORMAL;
        endfunction

        // ── Functional coverage model ────────────────────────────────────────
        // Samples while out of reset (one item per completed operation).
        covergroup cvr_grp();

            operation_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins op[] = {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S,
                             FSGNJX_S, FMIN_S, FMAX_S, FCVT_W_S, FCVT_WU_S, FMV_X_S,
                             FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                             FMV_S_X, NOOPERATION, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
                // RV64 only (Unpriv 20.7)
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

            // Operand classes of the three FPR operands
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

            // Result held by the consumer (hold with done) before it was taken: Result/Fflags stay stable
            held_cg: coverpoint sub_item.held iff(sub_item.rst) { bins none = {0}; bins one = {1}; bins several = {[2:$]}; }

            // Accrued exception flags (Unpriv F): each bit both ways
            NV_cg: coverpoint sub_item.Fflags.NV iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            DZ_cg: coverpoint sub_item.Fflags.DZ iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            OF_cg: coverpoint sub_item.Fflags.OF iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            UF_cg: coverpoint sub_item.Fflags.UF iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            NX_cg: coverpoint sub_item.Fflags.NX iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }

            // FMA sign variants (rs1*rs2 + rs3, rs1*rs2 - rs3, -(rs1*rs2) + rs3, -(rs1*rs2) - rs3)
            fma_op_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins fmadd = {FMADD_S}; bins fmsub = {FMSUB_S}; bins fnmsub = {FNMSUB_S}; bins fnmadd = {FNMADD_S};
            }

            // Float -> integer: destination format, and the input at each conversion limit.
            // Rounding precedes the range check, so an input one ulp off a limit also matters.
            fcvt_op_cg: coverpoint sub_item.operation iff(sub_item.rst)
            {
                bins w  = {FCVT_W_S};
                bins wu = {FCVT_WU_S};
                bins l  = {FCVT_L_S}  with (FINAL_DATA_WIDTH == 64);
                bins lu = {FCVT_LU_S} with (FINAL_DATA_WIDTH == 64);
            }
            fcvt_bound_cg: coverpoint sub_item.InA iff(sub_item.rst && (sub_item.operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S}))
            {
                bins p2_31 = {32'h4F000000};
                bins n2_31 = {32'hCF000000};
                bins p2_63 = {32'h5F000000};
                bins n2_63 = {32'hDF000000};
                bins p2_32 = {32'h4F800000};
                bins p2_64 = {32'h5F800000};
            }

            // Integer -> float: source value at the 32-bit and 64-bit edges (IntA zero-extended to 64 bits)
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

            // Tininess after rounding (Unpriv 20.5): exact subnormal (no UF), tiny and inexact (UF),
            // and a tiny-before-rounding value that rounds up to 2^-126 (NX only, no UF)
            tiny_cg: coverpoint tiny_class iff(sub_item.rst && is_arith)
            {
                bins sub_exact   = {TN_SUB_EXACT};
                bins sub_uf      = {TN_SUB_UF};
                bins minnorm_nx  = {TN_MINNORM_NX};
                ignore_bins other = {TN_OTHER};
            }

            // ── Crosses ──────────────────────────────────────────────────────
            operation_x_round_cx: cross operation_cg, round_mode_cg;
            InA_x_InB_class_cx:   cross InA_class_cg, InB_class_cg;

            // op x flag. A flag an operation cannot raise (Unpriv F, per-instruction flag column) is
            // ignored when set; clear is always reachable.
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
                ignore_bins cannot = !binsof(operation_cg) intersect {FADD_S, FSUB_S, FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}
                                     && binsof(OF_cg.hi);
            }
            op_x_UF_cx: cross operation_cg, UF_cg
            {
                // FADD/FSUB are exact whenever the result is tiny, so they cannot underflow
                ignore_bins cannot = !binsof(operation_cg) intersect {FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}
                                     && binsof(UF_cg.hi);
            }
            op_x_NX_cx: cross operation_cg, NX_cg
            {
                ignore_bins cannot = binsof(operation_cg) intersect {FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S, FMV_X_S, FEQ_S, FLT_S,
                                                                      FLE_S, FCLASS_S, FMV_S_X, NOOPERATION} && binsof(NX_cg.hi);
            }

            // Every FMA sign variant with every special class of each operand
            fma_x_InA_cx: cross fma_op_cg, InA_class_cg;
            fma_x_InB_cx: cross fma_op_cg, InB_class_cg;
            fma_x_InC_cx: cross fma_op_cg, InC_class_cg;

            // Conversion limit x destination format
            fcvt_bound_x_op_cx: cross fcvt_bound_cg, fcvt_op_cg;
            int_bound_x_op_cx:  cross int_bound_cg, i2f_op_cg;

        endgroup:cvr_grp

        function new (string name = "flp_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item  = t;
            ina_class = classify(t.InA);
            inb_class = classify(t.InB);
            inc_class = classify(t.InC);
            int_a64   = 64'(t.IntA);
            is_arith  = (t.operation inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S});
            tiny_class = TN_OTHER;
            if(t.Result[30:23] == 8'h00 && t.Result[22:0] != 0)
            begin
                if(t.Fflags.UF)
                    tiny_class = TN_SUB_UF;
                else
                    tiny_class = TN_SUB_EXACT;
            end
            else if(t.Result[30:0] == 31'h00800000 && t.Fflags.NX && !t.Fflags.UF)
                tiny_class = TN_MINNORM_NX;
            cvr_grp.sample();
        endfunction

    endclass:flp_subscriber

endpackage: flp_subscriber_pkg
