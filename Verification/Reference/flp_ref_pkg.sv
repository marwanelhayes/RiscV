// =============================================================================
// flp_ref_pkg.sv
// -----------------------------------------------------------------------------
// Bit-exact single-precision floating-point reference, written from the
// RISC-V Unprivileged ISA (F extension) and IEEE 754-2008, not from the RTL.
//
// Shared by the FPU predictor (flp_predictor_pkg) and the full-core ISA
// golden model (riscv_iss_pkg).
//
// Every arithmetic result is computed exactly with wide integers and rounded
// once (round_pack), so all five rounding modes, subnormals and the fused
// multiply-add are exact; no host float arithmetic is involved.
//   - Unpriv 20.3: every NaN result is the canonical NaN 0x7FC00000
//   - Unpriv 20.6: FMIN/FMAX, -0 < +0; one NaN operand -> the other operand;
//     both NaN -> canonical NaN; a signaling NaN input raises NV
//   - Unpriv 20.2 / 20.5: tininess is detected after rounding (UF = tiny and
//     inexact, where tiny is judged on the result rounded with an unbounded
//     exponent range)
//   - Unpriv 20.7 Table 28: out-of-range and NaN conversions saturate, NV set
//
// flp_ref_compute returns the accrued-flag contribution of one operation
// (fflags_t: NV DZ OF UF NX). Integer-destination ops (FCVT.W/WU/L/LU.S, FMV.X.W,
// FEQ/FLT/FLE, FCLASS) return int_res as a 64-bit XLEN-extended value (32-bit
// results sign-extended; an RV32 caller takes [31:0]); all others return res.
// =============================================================================
package flp_ref_pkg;

    import shared_pkg::*;

    localparam int FW = FINAL_FLP_WIDTH;
    localparam int EB = FINAL_FLP_EXP_BITS;
    localparam int FB = FINAL_FLP_FRAC_BITS;
    localparam int WIDE = 640;                  // product (2*24 bits) aligned to an addend: < 460 bits

    typedef logic [WIDE-1:0] wide_t;

    // Canonical quiet NaN
    localparam logic [FW-1:0] CANONICAL_NAN = {1'b0, {EB{1'b1}}, 1'b1, {(FB-1){1'b0}}};

    // Finite value = (-1)^sign * m * 2^e
    typedef struct {
        bit          sign;
        bit          nan, snan, inf, zero;
        logic [23:0] m;
        int          e;
    } fp_t;

    function automatic fp_t unpack(logic [31:0] b);
        fp_t u;
        u.sign = b[31];
        u.nan  = (b[30:23] == 8'hFF) && (b[22:0] != 0);
        u.snan = u.nan && !b[22];
        u.inf  = (b[30:23] == 8'hFF) && (b[22:0] == 0);
        u.zero = (b[30:0] == 0);
        if(b[30:23] == 0)
        begin
            u.m = {1'b0, b[22:0]};
            u.e = -149;
        end
        else
        begin
            u.m = {1'b1, b[22:0]};
            u.e = int'(b[30:23]) - 150;
        end
        return u;
    endfunction:unpack

    function automatic int bit_length(wide_t v);
        for(int i = WIDE-1; i >= 0; i--)
            if(v[i])
                return i + 1;
        return 0;
    endfunction:bit_length


    // Round to q: n = rounded magnitude in units of 2^q; inex = discarded bits non-zero.
    // A set sticky means the exact value is slightly larger than mag * 2^e (by less
    // than half a unit of mag's lsb).
    function automatic void round_at(input bit sign, input wide_t mag, input int e, input bit sticky,
                                     input round_mode_t rm, input int q,
                                     output wide_t n, output bit inex);
        int shift;
        bit g, s, up;
        shift = q - e;
        if(shift > 0)
        begin
            if(shift > WIDE)
            begin
                n = '0;
                g = 1'b0;
                s = (mag != 0) || sticky;
            end
            else
            begin
                n = mag >> shift;
                g = mag[shift-1];
                s = ((mag & ((wide_t'(1) << (shift-1)) - 1)) != 0) || sticky;
            end
        end
        else
        begin
            n = mag << (-shift);
            g = 1'b0;
            s = sticky;
        end
        // Unpriv 20.2 Table 34 rounding modes
        case(rm)
            RTZ:     up = 1'b0;
            RDN:     up = (g | s) & sign;
            RUP:     up = (g | s) & ~sign;
            RMM:     up = g;
            default: up = g & (s | n[0]);            // RNE (DYN resolved by the caller)
        endcase
        inex = g | s;
        n = n + up;
    endfunction:round_at

    // Round (-1)^sign * (mag + sticky_tail) * 2^e to binary32; mag != 0. ff gets NX, UF, OF.
    function automatic logic [31:0] round_pack(bit sign, wide_t mag, int e, bit sticky,
                                               round_mode_t rm, output fflags_t ff);
        int    p, big_e, q, exp_field;
        wide_t n, n2;
        bit    inex, inex2, tiny, to_inf;
        ff    = '0;
        p     = bit_length(mag);
        big_e = (p - 1) + e;                         // 2^big_e <= |value| < 2^(big_e+1)
        q     = (big_e < -126) ? -149 : big_e - 23;  // weight of the result lsb
        round_at(sign, mag, e, sticky, rm, q, n, inex);
        // Tininess after rounding: round with an unbounded exponent (24-bit precision); the
        // result is tiny unless that rounding reaches 2^-126
        tiny = 1'b0;
        if(big_e < -126)
        begin
            round_at(sign, mag, e, sticky, rm, big_e - 23, n2, inex2);
            tiny = !((big_e == -127) && (n2 == (wide_t'(1) << 24)));
        end
        ff.NX = inex;
        ff.UF = tiny && inex;
        if(n == (wide_t'(1) << 24))
        begin
            n = n >> 1;
            q = q + 1;
        end
        if(n < (wide_t'(1) << 23))
            return {sign, 8'h00, n[22:0]};           // subnormal (or zero after rounding)
        exp_field = q + 150;
        if(exp_field >= 255)
        begin
            // Unpriv 20.2: overflow rounds to infinity or the largest finite number
            ff.OF = 1'b1;
            ff.NX = 1'b1;
            to_inf = (rm == RTZ) ? 1'b0 : (rm == RDN) ? sign : (rm == RUP) ? ~sign : 1'b1;
            return to_inf ? {sign, 8'hFF, 23'b0} : {sign, 8'hFE, {23{1'b1}}};
        end
        return {sign, exp_field[7:0], n[22:0]};
    endfunction:round_pack

    // One exact sum of two non-zero finite terms (-1)^s * m * 2^e, rounded once.
    function automatic logic [31:0] add_terms(bit s1, wide_t m1, int e1, bit s2, wide_t m2, int e2,
                                              round_mode_t rm, output fflags_t ff);
        wide_t ma, mb, mag;
        int    e;
        bit    sign;
        e  = (e1 < e2) ? e1 : e2;
        ma = m1 << (e1 - e);
        mb = m2 << (e2 - e);
        if(s1 == s2)
        begin
            mag  = ma + mb;
            sign = s1;
        end
        else if(ma >= mb)
        begin
            mag  = ma - mb;
            sign = s1;
        end
        else
        begin
            mag  = mb - ma;
            sign = s2;
        end
        if(mag == 0)
        begin
            ff = '0;
            return {(rm == RDN), 31'b0};             // Unpriv 20.2: exact zero sum is +0, -0 only in RDN
        end
        return round_pack(sign, mag, e, 1'b0, rm, ff);
    endfunction:add_terms

    // (-1)^NegProd * A*B + (-1)^NegAdd * C with one rounding; NoAdd = plain A*B.
    // FADD/FSUB are A*1.0 + B, FMUL is NoAdd, FMADD/FMSUB/FNMSUB/FNMADD use the sign flags.
    function automatic logic [31:0] fma_core(logic [31:0] ab, logic [31:0] bb, logic [31:0] cb,
                                             bit neg_prod, bit neg_add, bit no_add,
                                             round_mode_t rm, output fflags_t ff);
        fp_t a, b, c;
        bit  sp, sc, inf_x_zero;
        a  = unpack(ab);
        b  = unpack(bb);
        c  = unpack(cb);
        sp = a.sign ^ b.sign ^ neg_prod;
        sc = c.sign ^ neg_add;
        ff = '0;
        inf_x_zero = (a.inf && b.zero) || (a.zero && b.inf);
        if(inf_x_zero)
        begin
            // Unpriv 20.6: NV for inf*0 even when the addend is a quiet NaN
            ff.NV = 1'b1;
            return CANONICAL_NAN;
        end
        if(a.nan || b.nan || (!no_add && c.nan))
        begin
            ff.NV = a.snan || b.snan || (!no_add && c.snan);
            return CANONICAL_NAN;
        end
        if(a.inf || b.inf)
        begin
            if(!no_add && c.inf && (sc != sp))
            begin
                ff.NV = 1'b1;                        // inf - inf
                return CANONICAL_NAN;
            end
            return {sp, 8'hFF, 23'b0};
        end
        if(!no_add && c.inf)
            return {sc, 8'hFF, 23'b0};
        if(a.zero || b.zero)
        begin
            if(no_add)
                return {sp, 31'b0};
            if(c.zero)
                return {(sp == sc) ? sp : (rm == RDN), 31'b0};
            return {sc, cb[30:0]};                   // exact: the addend
        end
        if(no_add || c.zero)
            return round_pack(sp, wide_t'(a.m) * wide_t'(b.m), a.e + b.e, 1'b0, rm, ff);
        return add_terms(sp, wide_t'(a.m) * wide_t'(b.m), a.e + b.e, sc, wide_t'(c.m), c.e, rm, ff);
    endfunction:fma_core

    function automatic logic [31:0] exact_div(fp_t a, fp_t b, round_mode_t rm, output fflags_t ff);
        localparam int K = 64;                       // extra quotient bits
        wide_t num, quo, rem;
        num = wide_t'(a.m) << K;
        quo = num / wide_t'(b.m);
        rem = num % wide_t'(b.m);
        return round_pack(a.sign ^ b.sign, quo, a.e - b.e - K, (rem != 0), rm, ff);
    endfunction:exact_div

    function automatic logic [31:0] exact_sqrt(fp_t a, round_mode_t rm, output fflags_t ff);
        localparam int K = 64;                       // result gets K fraction bits
        wide_t m, root, bitv, rem;
        int    e;
        m = wide_t'(a.m);
        e = a.e;
        if(e % 2 != 0)                               // make the exponent even
        begin
            m = m << 1;
            e = e - 1;
        end
        m = m << (2*K);
        // Integer square root, one result bit per step
        root = '0;
        rem  = m;
        bitv = wide_t'(1) << (WIDE-2);
        while(bitv > rem) bitv = bitv >> 2;
        while(bitv != 0)
        begin
            if(rem >= root + bitv)
            begin
                rem  = rem - (root + bitv);
                root = (root >> 1) + bitv;
            end
            else
                root = root >> 1;
            bitv = bitv >> 2;
        end
        return round_pack(1'b0, root, (e - 2*K) / 2, (rem != 0), rm, ff);
    endfunction:exact_sqrt

    // ── Comparisons (true IEEE semantics: NaN unordered, -0 == +0) ───────────
    function automatic bit fp_lt(fp_t a, fp_t b, logic [31:0] ab, logic [31:0] bb);
        if(a.nan || b.nan)
            return 1'b0;
        if(a.zero && b.zero)
            return 1'b0;
        if(a.sign != b.sign)
            return a.sign;   // negative < positive (zeros handled above)
        if(a.sign)
            return (ab[30:0] > bb[30:0]);
        return (ab[30:0] < bb[30:0]);
    endfunction:fp_lt

    function automatic bit fp_eq(fp_t a, fp_t b, logic [31:0] ab, logic [31:0] bb);
        if(a.nan || b.nan)
            return 1'b0;
        if(a.zero && b.zero)
            return 1'b1;
        return (ab == bb);
    endfunction:fp_eq

    // FMIN/FMAX ordering: -0 is below +0
    function automatic bit fp_lt_signed_zero(fp_t a, fp_t b, logic [31:0] ab, logic [31:0] bb);
        if(a.zero && b.zero)
            return a.sign && !b.sign;
        return fp_lt(a, b, ab, bb);
    endfunction:fp_lt_signed_zero

    // ── Conversions ───────────────────────────────────────────────────────────
    // Unpriv 20.7 Table 28. Round to an integer by rm first, then range-check the
    // rounded value. Out of range or NaN: NV, saturated result, no NX; else NX if inexact.
    // The 32-bit result (W forms) is sign-extended to 64 bits, also for FCVT.WU.S.
    function automatic logic [63:0] fcvt_to_int(logic [31:0] ab, round_mode_t rm, bit is_unsigned,
                                                bit is_long, output fflags_t ff);
        fp_t   a;
        wide_t n, maxpos, maxneg;
        bit    g, s, up, invalid;
        logic [63:0] r;
        int    bits;
        a    = unpack(ab);
        ff   = '0;
        bits = is_long ? 64 : 32;
        if(is_unsigned)
        begin
            maxpos = (wide_t'(1) << bits) - 1;
            maxneg = '0;
        end
        else
        begin
            maxpos = (wide_t'(1) << (bits-1)) - 1;
            maxneg = wide_t'(1) << (bits-1);
        end
        g = 1'b0;
        s = 1'b0;
        n = '0;
        invalid = 1'b0;
        if(a.nan)
        begin
            invalid = 1'b1;
            a.sign  = 1'b0;                          // NaN converts like +infinity
        end
        else if(a.inf)
            invalid = 1'b1;
        else if(a.e >= 0)
        begin
            if(a.e > 70)
                invalid = 1'b1;                      // |value| >= 2^70
            else
                n = wide_t'(a.m) << a.e;
        end
        else if(-a.e > 30)
            s = (a.m != 0);                          // |value| < 2^-6
        else
        begin
            n = wide_t'(a.m) >> (-a.e);
            g = a.m[-a.e - 1];
            s = ((wide_t'(a.m) & ((wide_t'(1) << (-a.e - 1)) - 1)) != 0);
        end
        if(!invalid)
        begin
            case(rm)
                RTZ:     up = 1'b0;
                RDN:     up = (g | s) & a.sign;
                RUP:     up = (g | s) & ~a.sign;
                RMM:     up = g;
                default: up = g & (s | n[0]);
            endcase
            n = n + up;
            if(a.sign)
                invalid = (n > maxneg);
            else
                invalid = (n > maxpos);
        end
        if(invalid)
        begin
            ff.NV = 1'b1;
            if(a.sign)
                n = maxneg;
            else
                n = maxpos;
        end
        else
            ff.NX = g | s;
        if(a.sign && !invalid)
            r = -n[63:0];
        else if(a.sign)
            r = -maxneg[63:0];
        else
            r = n[63:0];
        if(!is_long)
            r = {{32{r[31]}}, r[31:0]};
        return r;
    endfunction:fcvt_to_int

    // FCVT.S.W/WU use the low 32 bits of the integer register; .L/.LU all 64
    function automatic logic [31:0] fcvt_from_int(logic [63:0] iv, bit is_unsigned, bit is_long,
                                                  round_mode_t rm, output fflags_t ff);
        bit          sign;
        logic [63:0] v, neg;
        wide_t       mag;
        ff = '0;
        if(is_long)
            v = iv;
        else if(is_unsigned)
            v = {32'b0, iv[31:0]};
        else
            v = {{32{iv[31]}}, iv[31:0]};
        sign = !is_unsigned && v[63];
        neg  = -v;
        mag  = sign ? wide_t'(neg) : wide_t'(v);
        if(mag == 0)
            return 32'h0;
        return round_pack(sign, mag, 0, 1'b0, rm, ff);
    endfunction:fcvt_from_int

    function automatic int fclass_s(input logic [FW-1:0] bits);
        bit sign = bits[FW-1];
        logic [EB-1:0] exp_bits  = bits[FW-2 -: EB];
        logic [FB-1:0] frac_bits = bits[FB-1:0];
        int c = 0;
        if(exp_bits == {EB{1'b1}}) begin
            if(frac_bits == 0)
                c = sign ? (1<<0) : (1<<7);
            else if(frac_bits[FB-1] == 0)
                c = (1<<8);   // signaling NaN
            else
                c = (1<<9);   // quiet NaN
        end
        else if(exp_bits == 0) begin
            if(frac_bits == 0)
                c = sign ? (1<<3) : (1<<4);
            else
                c = sign ? (1<<2) : (1<<5);
        end
        else
            c = sign ? (1<<1) : (1<<6);
        return c;
    endfunction:fclass_s


    function automatic bit is_int_op(fpu_operation_t operation);
        return operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S, FMV_X_S, FEQ_S, FLT_S, FLE_S, FCLASS_S};
    endfunction:is_int_op

    // ── Result and accrued flags of one FPU operation ────────────────────────
    // a, b, c: FP operands (rs1, rs2, rs3); int_a: integer rs1 (FCVT.S.[L|W][U], FMV.W.X).
    // FP result in res, integer result (XLEN-extended to 64 bits) in int_res.
    function automatic void flp_ref_compute(
        input  fpu_operation_t      operation,
        input  round_mode_t         round_mode,
        input  logic [FW-1:0]       a,
        input  logic [FW-1:0]       b,
        input  logic [FW-1:0]       c,
        input  logic [63:0]         int_a,
        output fflags_t             ff,
        output logic [FW-1:0]       res,
        output logic [63:0]         int_res
    );
        fp_t         fa, fb;
        round_mode_t rm;
        fa  = unpack(a);
        fb  = unpack(b);
        rm  = (round_mode == DYN) ? RNE : round_mode;    // DYN is resolved by the core
        ff      = '0;
        res     = '0;
        int_res = '0;

        case(operation)
            // Unpriv 20.6: FADD = rs1*1 + rs2, FSUB = rs1*1 - rs2, FMUL = rs1*rs2
            FADD_S:    res = fma_core(a, 32'h3F800000, b, 1'b0, 1'b0, 1'b0, rm, ff);
            FSUB_S:    res = fma_core(a, 32'h3F800000, b, 1'b0, 1'b1, 1'b0, rm, ff);
            FMUL_S:    res = fma_core(a, b, 32'h0, 1'b0, 1'b0, 1'b1, rm, ff);
            // Unpriv 20.6: FMADD rs1*rs2+rs3, FMSUB rs1*rs2-rs3, FNMSUB -(rs1*rs2)+rs3, FNMADD -(rs1*rs2)-rs3
            FMADD_S:   res = fma_core(a, b, c, 1'b0, 1'b0, 1'b0, rm, ff);
            FMSUB_S:   res = fma_core(a, b, c, 1'b0, 1'b1, 1'b0, rm, ff);
            FNMSUB_S:  res = fma_core(a, b, c, 1'b1, 1'b0, 1'b0, rm, ff);
            FNMADD_S:  res = fma_core(a, b, c, 1'b1, 1'b1, 1'b0, rm, ff);
            FDIV_S: begin
                if(fa.nan || fb.nan)
                begin
                    res   = CANONICAL_NAN;
                    ff.NV = fa.snan || fb.snan;
                end
                else if((fa.inf && fb.inf) || (fa.zero && fb.zero))
                begin
                    res   = CANONICAL_NAN;
                    ff.NV = 1'b1;
                end
                else if(fb.zero)
                begin
                    res = {fa.sign ^ fb.sign, 8'hFF, 23'b0};
                    ff.DZ = !fa.inf;                 // Unpriv 20.6: DZ for finite non-zero / 0
                end
                else if(fa.inf)
                    res = {fa.sign ^ fb.sign, 8'hFF, 23'b0};
                else if(fa.zero || fb.inf)
                    res = {fa.sign ^ fb.sign, 31'b0};
                else
                    res = exact_div(fa, fb, rm, ff);
            end
            FSQRT_S: begin
                if(fa.nan)
                begin
                    res   = CANONICAL_NAN;
                    ff.NV = fa.snan;
                end
                else if(fa.zero)
                    res = a;                         // sqrt(-0) = -0
                else if(fa.sign)
                begin
                    res   = CANONICAL_NAN;
                    ff.NV = 1'b1;
                end
                else if(fa.inf)
                    res = a;
                else
                    res = exact_sqrt(fa, rm, ff);
            end
            // Unpriv 20.7: sign injection is bitwise, no flags, NaN payloads preserved
            FSGNJ_S:   res = {b[FW-1],           a[FW-2:0]};
            FSGNJN_S:  res = {~b[FW-1],          a[FW-2:0]};
            FSGNJX_S:  res = {b[FW-1]^a[FW-1],   a[FW-2:0]};
            FMIN_S, FMAX_S: begin
                ff.NV = fa.snan || fb.snan;
                if(fa.nan && fb.nan)
                    res = CANONICAL_NAN;
                else if(fa.nan)
                    res = b;
                else if(fb.nan)
                    res = a;
                else if(operation == FMIN_S)
                    res = fp_lt_signed_zero(fa, fb, a, b) ? a : b;
                else
                    res = fp_lt_signed_zero(fb, fa, b, a) ? a : b;
            end
            FCVT_W_S:  int_res = fcvt_to_int(a, rm, 1'b0, 1'b0, ff);
            FCVT_WU_S: int_res = fcvt_to_int(a, rm, 1'b1, 1'b0, ff);
            FCVT_L_S:  int_res = fcvt_to_int(a, rm, 1'b0, 1'b1, ff);
            FCVT_LU_S: int_res = fcvt_to_int(a, rm, 1'b1, 1'b1, ff);
            FMV_X_S:   int_res = {{32{a[31]}}, a};   // Unpriv 20.8: sign-extended on RV64
            // Unpriv 20.8: FEQ quiet (NV only for sNaN), FLT/FLE signaling (NV for any NaN)
            FEQ_S: begin
                int_res = 64'(fp_eq(fa, fb, a, b));
                ff.NV   = fa.snan || fb.snan;
            end
            FLT_S: begin
                int_res = 64'(fp_lt(fa, fb, a, b));
                ff.NV   = fa.nan || fb.nan;
            end
            FLE_S: begin
                int_res = 64'(fp_lt(fa, fb, a, b) || fp_eq(fa, fb, a, b));
                ff.NV   = fa.nan || fb.nan;
            end
            FCLASS_S:  int_res = 64'(fclass_s(a));
            FCVT_S_W:  res = fcvt_from_int(int_a, 1'b0, 1'b0, rm, ff);
            FCVT_S_WU: res = fcvt_from_int(int_a, 1'b1, 1'b0, rm, ff);
            FCVT_S_L:  res = fcvt_from_int(int_a, 1'b0, 1'b1, rm, ff);
            FCVT_S_LU: res = fcvt_from_int(int_a, 1'b1, 1'b1, rm, ff);
            FMV_S_X:   res = int_a[31:0];
            default: ;
        endcase
    endfunction:flp_ref_compute

    // ── Self-check: hand-computed vectors, each citing the rule it checks ────
    int selftest_count;
    int selftest_errors;

    task automatic flp_ref_chk(string rule, fpu_operation_t op, round_mode_t rm, logic [31:0] a, logic [31:0] b,
                       logic [31:0] c, logic [63:0] int_a, logic [63:0] exp_val, logic [4:0] exp_ff);
        fflags_t     ff;
        logic [31:0] res;
        logic [63:0] ires, got;
        flp_ref_compute(op, rm, a, b, c, int_a, ff, res, ires);
        if(is_int_op(op))
            got = ires;
        else
            got = 64'(res);
        selftest_count++;
        if(got !== exp_val || ff !== exp_ff)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [%s] op=%s rm=%s a=%h b=%h c=%h ia=%h : got %h ff=%b, want %h ff=%b",
                   rule, op.name(), rm.name(), a, b, c, int_a, got, ff, exp_val, exp_ff);
        end
    endtask: flp_ref_chk

    task automatic flp_ref_selftest();
        localparam logic [31:0] ONE = 32'h3F800000, TWO = 32'h40000000, THREE = 32'h40400000,
                                HALF = 32'h3F000000, NEG1 = 32'hBF800000, PZ = 32'h0, NZ = 32'h80000000,
                                PINF = 32'h7F800000, NINF = 32'hFF800000, QNAN = 32'h7FC00000,
                                SNAN = 32'h7F800001, FMAX = 32'h7F7FFFFF, MINSUB = 32'h00000001,
                                MINNORM = 32'h00800000;
        localparam logic [4:0] NONE = 5'b00000, NV = 5'b10000, DZ = 5'b01000, OF = 5'b00100,
                               UF = 5'b00010, NX = 5'b00001;
        selftest_count  = 0;
        selftest_errors = 0;

        // FADD / FSUB (Unpriv 20.6, 20.2 rounding, accrued flags)
        flp_ref_chk("20.6 FADD exact 1+2=3",                       FADD_S, RNE, ONE, TWO, 0, 0, 64'h40400000, NONE);
        flp_ref_chk("20.6 FSUB exact 3-1=2",                       FSUB_S, RNE, THREE, ONE, 0, 0, 64'h40000000, NONE);
        flp_ref_chk("20.2 RNE tie 1+2^-24 -> even 1.0, NX",        FADD_S, RNE, ONE, 32'h33800000, 0, 0, 64'h3F800000, NX);
        flp_ref_chk("20.2 RUP 1+2^-24 -> next up, NX",             FADD_S, RUP, ONE, 32'h33800000, 0, 0, 64'h3F800001, NX);
        flp_ref_chk("20.2 RMM tie 1+2^-24 -> away, NX",            FADD_S, RMM, ONE, 32'h33800000, 0, 0, 64'h3F800001, NX);
        flp_ref_chk("20.2 RTZ 1+2^-24 -> 1.0, NX",                 FADD_S, RTZ, ONE, 32'h33800000, 0, 0, 64'h3F800000, NX);
        flp_ref_chk("20.2 RDN 1+2^-24 -> 1.0, NX",                 FADD_S, RDN, ONE, 32'h33800000, 0, 0, 64'h3F800000, NX);
        flp_ref_chk("20.2 RDN -1-2^-24 -> next down, NX",          FADD_S, RDN, NEG1, 32'hB3800000, 0, 0, 64'hBF800001, NX);
        flp_ref_chk("20.2 exact zero sum 1+(-1) RNE = +0",         FADD_S, RNE, ONE, NEG1, 0, 0, 64'h00000000, NONE);
        flp_ref_chk("20.2 exact zero sum 1+(-1) RDN = -0",         FADD_S, RDN, ONE, NEG1, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 exact zero diff 1-1 RDN = -0",           FSUB_S, RDN, ONE, ONE, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 (-0)+(-0) RNE = -0",                     FADD_S, RNE, NZ, NZ, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 (+0)+(-0) RNE = +0",                     FADD_S, RNE, PZ, NZ, 0, 0, 64'h00000000, NONE);
        flp_ref_chk("20.2 (+0)+(-0) RDN = -0",                     FADD_S, RDN, PZ, NZ, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 subnormal sum exact, no UF",             FADD_S, RNE, MINSUB, MINSUB, 0, 0, 64'h00000002, NONE);
        flp_ref_chk("20.2 min normal - min subnormal exact",       FSUB_S, RNE, MINNORM, MINSUB, 0, 0, 64'h007FFFFF, NONE);
        flp_ref_chk("20.2 OF RNE max+max -> inf, OF|NX",           FADD_S, RNE, FMAX, FMAX, 0, 0, 64'h7F800000, OF | NX);
        flp_ref_chk("20.2 OF RTZ max+max -> max finite",           FADD_S, RTZ, FMAX, FMAX, 0, 0, 64'h7F7FFFFF, OF | NX);
        flp_ref_chk("20.2 OF RDN +max+max -> max finite",          FADD_S, RDN, FMAX, FMAX, 0, 0, 64'h7F7FFFFF, OF | NX);
        flp_ref_chk("20.2 OF RUP -max-max -> -max finite",         FADD_S, RUP, 32'hFF7FFFFF, 32'hFF7FFFFF, 0, 0, 64'hFF7FFFFF, OF | NX);
        flp_ref_chk("20.2 inf + (-inf) -> canonical NaN, NV",      FADD_S, RNE, PINF, NINF, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 inf - inf -> canonical NaN, NV",         FSUB_S, RNE, PINF, PINF, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.3 sNaN + 1 -> canonical NaN, NV",          FADD_S, RNE, SNAN, ONE, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.3 qNaN + 1 -> canonical NaN, no NV",       FADD_S, RNE, QNAN, ONE, 0, 0, 64'h7FC00000, NONE);
        flp_ref_chk("20.3 inf + 1 = inf, no flags",                FADD_S, RNE, PINF, ONE, 0, 0, 64'h7F800000, NONE);

        // FMUL
        flp_ref_chk("20.6 FMUL 1.5*2 = 3",                         FMUL_S, RNE, 32'h3FC00000, TWO, 0, 0, 64'h40400000, NONE);
        flp_ref_chk("20.6 FMUL inf*0 -> canonical NaN, NV",        FMUL_S, RNE, PINF, PZ, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.6 FMUL (-0)*1 = -0",                       FMUL_S, RNE, NZ, ONE, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 FMUL OF max*2, OF|NX",                   FMUL_S, RNE, FMAX, TWO, 0, 0, 64'h7F800000, OF | NX);
        flp_ref_chk("20.2 FMUL UF RNE minsub*0.5 -> 0, UF|NX",     FMUL_S, RNE, MINSUB, HALF, 0, 0, 64'h00000000, UF | NX);
        flp_ref_chk("20.2 FMUL UF RUP minsub*0.5 -> minsub",       FMUL_S, RUP, MINSUB, HALF, 0, 0, 64'h00000001, UF | NX);
        flp_ref_chk("20.2 tininess after rounding: RNE rounds up to 2^-126 -> NX only",
            FMUL_S, RNE, 32'h3F800001, 32'h007FFFFF, 0, 0, 64'h00800000, NX);
        flp_ref_chk("20.2 tininess after rounding: RTZ stays below 2^-126 -> UF|NX",
            FMUL_S, RTZ, 32'h3F800001, 32'h007FFFFF, 0, 0, 64'h007FFFFF, UF | NX);
        flp_ref_chk("20.2 subnormal result exact: minnorm*0.5, no UF", FMUL_S, RNE, MINNORM, HALF, 0, 0, 64'h00400000, NONE);

        // FMA family
        flp_ref_chk("20.6 FMADD 2*3+1 = 7",                        FMADD_S,  RNE, TWO, THREE, ONE, 0, 64'h40E00000, NONE);
        flp_ref_chk("20.6 FMSUB 2*3-1 = 5",                        FMSUB_S,  RNE, TWO, THREE, ONE, 0, 64'h40A00000, NONE);
        flp_ref_chk("20.6 FNMSUB -(2*3)+1 = -5",                   FNMSUB_S, RNE, TWO, THREE, ONE, 0, 64'hC0A00000, NONE);
        flp_ref_chk("20.6 FNMADD -(2*3)-1 = -7",                   FNMADD_S, RNE, TWO, THREE, ONE, 0, 64'hC0E00000, NONE);
        flp_ref_chk("20.6 fused single rounding RNE (1+2^-23)^2-1", FMADD_S, RNE, 32'h3F800001, 32'h3F800001, NEG1, 0, 64'h34800000, NX);
        flp_ref_chk("20.6 fused single rounding RUP (1+2^-23)^2-1", FMADD_S, RUP, 32'h3F800001, 32'h3F800001, NEG1, 0, 64'h34800001, NX);
        flp_ref_chk("20.6 FMADD inf*0 + qNaN -> canonical NaN, NV", FMADD_S, RNE, PINF, PZ, QNAN, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.6 FNMADD 0*inf + qNaN -> NV",              FNMADD_S, RNE, PZ, PINF, QNAN, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.3 FMADD 1*1 + sNaN -> NV",                 FMADD_S, RNE, ONE, ONE, SNAN, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.3 FMADD 1*1 + qNaN -> no NV",              FMADD_S, RNE, ONE, ONE, QNAN, 0, 64'h7FC00000, NONE);
        flp_ref_chk("20.6 FMADD inf*1 + (-inf) -> NV",             FMADD_S, RNE, PINF, ONE, NINF, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.6 FNMSUB -(inf*1) + inf -> NV",            FNMSUB_S, RNE, PINF, ONE, PINF, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.6 FMADD 2*3 + inf = inf, no flags",        FMADD_S, RNE, TWO, THREE, PINF, 0, 64'h7F800000, NONE);
        flp_ref_chk("20.2 FMADD exact zero 1*1+(-1) RNE = +0",     FMADD_S, RNE, ONE, ONE, NEG1, 0, 64'h00000000, NONE);
        flp_ref_chk("20.2 FMADD exact zero 1*1+(-1) RDN = -0",     FMADD_S, RDN, ONE, ONE, NEG1, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 FMADD (+0*5)+(-0) RDN = -0",             FMADD_S, RDN, PZ, 32'h40A00000, NZ, 0, 64'h80000000, NONE);
        flp_ref_chk("20.2 FMADD (+0*5)+(-0) RNE = +0",             FMADD_S, RNE, PZ, 32'h40A00000, NZ, 0, 64'h00000000, NONE);
        flp_ref_chk("20.2 FMADD 0*5 + 3 = 3 exact",                FMADD_S, RNE, PZ, 32'h40A00000, THREE, 0, 64'h40400000, NONE);
        flp_ref_chk("20.2 FMADD OF max*2 + 0 -> inf, OF|NX",       FMADD_S, RNE, FMAX, TWO, PZ, 0, 64'h7F800000, OF | NX);
        flp_ref_chk("20.2 FMADD UF minsub*0.5 + 0 RNE, UF|NX",     FMADD_S, RNE, MINSUB, HALF, PZ, 0, 64'h00000000, UF | NX);

        // FDIV / FSQRT
        flp_ref_chk("20.6 FDIV 6/2 = 3",                           FDIV_S, RNE, 32'h40C00000, TWO, 0, 0, 64'h40400000, NONE);
        flp_ref_chk("20.2 FDIV 1/3 RNE",                           FDIV_S, RNE, ONE, THREE, 0, 0, 64'h3EAAAAAB, NX);
        flp_ref_chk("20.2 FDIV 1/3 RTZ",                           FDIV_S, RTZ, ONE, THREE, 0, 0, 64'h3EAAAAAA, NX);
        flp_ref_chk("20.2 FDIV 1/0 -> inf, DZ",                    FDIV_S, RNE, ONE, PZ, 0, 0, 64'h7F800000, DZ);
        flp_ref_chk("20.2 FDIV -1/+0 -> -inf, DZ",                 FDIV_S, RNE, NEG1, PZ, 0, 0, 64'hFF800000, DZ);
        flp_ref_chk("20.2 FDIV inf/0 -> inf, no DZ",               FDIV_S, RNE, PINF, PZ, 0, 0, 64'h7F800000, NONE);
        flp_ref_chk("20.2 FDIV 0/0 -> canonical NaN, NV",          FDIV_S, RNE, PZ, PZ, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 FDIV inf/inf -> canonical NaN, NV",      FDIV_S, RNE, PINF, PINF, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.3 FDIV sNaN/1 -> NV",                      FDIV_S, RNE, SNAN, ONE, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 FDIV 1/inf = +0",                        FDIV_S, RNE, ONE, PINF, 0, 0, 64'h00000000, NONE);
        flp_ref_chk("20.2 FDIV UF minnorm/3 RNE, tiny and inexact", FDIV_S, RNE, MINNORM, THREE, 0, 0, 64'h002AAAAB, UF | NX);
        flp_ref_chk("20.6 FSQRT 4 = 2",                            FSQRT_S, RNE, 32'h40800000, 0, 0, 0, 64'h40000000, NONE);
        flp_ref_chk("20.2 FSQRT 2 RNE",                            FSQRT_S, RNE, TWO, 0, 0, 0, 64'h3FB504F3, NX);
        flp_ref_chk("20.2 FSQRT 2 RUP",                            FSQRT_S, RUP, TWO, 0, 0, 0, 64'h3FB504F4, NX);
        flp_ref_chk("20.2 FSQRT -1 -> canonical NaN, NV",          FSQRT_S, RNE, NEG1, 0, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 FSQRT -inf -> NV",                       FSQRT_S, RNE, NINF, 0, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 FSQRT -0 = -0",                          FSQRT_S, RNE, NZ, 0, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.3 FSQRT sNaN -> NV",                       FSQRT_S, RNE, SNAN, 0, 0, 0, 64'h7FC00000, NV);
        flp_ref_chk("20.2 FSQRT +inf = +inf",                      FSQRT_S, RNE, PINF, 0, 0, 0, 64'h7F800000, NONE);

        // Sign injection, FMV
        flp_ref_chk("20.7 FSGNJ 1,-1 -> -1",                       FSGNJ_S,  RNE, ONE, NEG1, 0, 0, 64'hBF800000, NONE);
        flp_ref_chk("20.7 FSGNJN 1,-1 -> 1",                       FSGNJN_S, RNE, ONE, NEG1, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.7 FSGNJX -1,-1 -> 1",                      FSGNJX_S, RNE, NEG1, NEG1, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.7 FSGNJ keeps sNaN payload, no NV",        FSGNJ_S,  RNE, SNAN, PZ, 0, 0, 64'h7F800001, NONE);
        flp_ref_chk("20.8 FMV.X.W sign-extends (RV64)",            FMV_X_S, RNE, 32'h80000000, 0, 0, 0, 64'hFFFFFFFF80000000, NONE);
        flp_ref_chk("20.8 FMV.X.W positive",                       FMV_X_S, RNE, 32'h3F800000, 0, 0, 0, 64'h000000003F800000, NONE);
        flp_ref_chk("20.8 FMV.W.X takes low 32 bits",              FMV_S_X, RNE, 0, 0, 0, 64'h123456789ABCDEF0, 64'h9ABCDEF0, NONE);

        // FMIN / FMAX
        flp_ref_chk("20.6 FMIN -0 < +0 -> -0",                     FMIN_S, RNE, PZ, NZ, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.6 FMAX -0 < +0 -> +0",                     FMAX_S, RNE, NZ, PZ, 0, 0, 64'h00000000, NONE);
        flp_ref_chk("20.6 FMIN 1,2 -> 1",                          FMIN_S, RNE, ONE, TWO, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMAX -1,-2 -> -1",                       FMAX_S, RNE, NEG1, 32'hC0000000, 0, 0, 64'hBF800000, NONE);
        flp_ref_chk("20.6 FMIN qNaN,1 -> 1, no NV",                FMIN_S, RNE, QNAN, ONE, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMAX 1,qNaN -> 1, no NV",                FMAX_S, RNE, ONE, QNAN, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMIN sNaN,1 -> 1, NV",                   FMIN_S, RNE, SNAN, ONE, 0, 0, 64'h3F800000, NV);
        flp_ref_chk("20.6 FMIN qNaN,qNaN -> canonical NaN",        FMIN_S, RNE, 32'h7FC00001, QNAN, 0, 0, 64'h7FC00000, NONE);
        flp_ref_chk("20.6 FMAX sNaN,sNaN -> canonical NaN, NV",    FMAX_S, RNE, SNAN, SNAN, 0, 0, 64'h7FC00000, NV);

        // Compares
        flp_ref_chk("20.8 FEQ qNaN,1 -> 0, quiet (no NV)",         FEQ_S, RNE, QNAN, ONE, 0, 0, 64'h0, NONE);
        flp_ref_chk("20.8 FEQ sNaN,1 -> 0, NV",                    FEQ_S, RNE, SNAN, ONE, 0, 0, 64'h0, NV);
        flp_ref_chk("20.8 FLT qNaN,1 -> 0, signaling NV",          FLT_S, RNE, QNAN, ONE, 0, 0, 64'h0, NV);
        flp_ref_chk("20.8 FLE 1,qNaN -> 0, signaling NV",          FLE_S, RNE, ONE, QNAN, 0, 0, 64'h0, NV);
        flp_ref_chk("20.8 FEQ -0,+0 -> 1",                         FEQ_S, RNE, NZ, PZ, 0, 0, 64'h1, NONE);
        flp_ref_chk("20.8 FLT -0,+0 -> 0",                         FLT_S, RNE, NZ, PZ, 0, 0, 64'h0, NONE);
        flp_ref_chk("20.8 FLT 1,2 -> 1",                           FLT_S, RNE, ONE, TWO, 0, 0, 64'h1, NONE);
        flp_ref_chk("20.8 FLT -2,-1 -> 1",                         FLT_S, RNE, 32'hC0000000, NEG1, 0, 0, 64'h1, NONE);
        flp_ref_chk("20.8 FLE 2,2 -> 1",                           FLE_S, RNE, TWO, TWO, 0, 0, 64'h1, NONE);
        flp_ref_chk("20.8 FLE 2,1 -> 0",                           FLE_S, RNE, TWO, ONE, 0, 0, 64'h0, NONE);

        // FCLASS
        flp_ref_chk("20.9 FCLASS -inf",                            FCLASS_S, RNE, NINF, 0, 0, 0, 64'h001, NONE);
        flp_ref_chk("20.9 FCLASS -normal",                         FCLASS_S, RNE, NEG1, 0, 0, 0, 64'h002, NONE);
        flp_ref_chk("20.9 FCLASS -subnormal",                      FCLASS_S, RNE, 32'h80000001, 0, 0, 0, 64'h004, NONE);
        flp_ref_chk("20.9 FCLASS -0",                              FCLASS_S, RNE, NZ, 0, 0, 0, 64'h008, NONE);
        flp_ref_chk("20.9 FCLASS +0",                              FCLASS_S, RNE, PZ, 0, 0, 0, 64'h010, NONE);
        flp_ref_chk("20.9 FCLASS +subnormal",                      FCLASS_S, RNE, MINSUB, 0, 0, 0, 64'h020, NONE);
        flp_ref_chk("20.9 FCLASS +normal",                         FCLASS_S, RNE, ONE, 0, 0, 0, 64'h040, NONE);
        flp_ref_chk("20.9 FCLASS +inf",                            FCLASS_S, RNE, PINF, 0, 0, 0, 64'h080, NONE);
        flp_ref_chk("20.9 FCLASS sNaN",                            FCLASS_S, RNE, SNAN, 0, 0, 0, 64'h100, NONE);
        flp_ref_chk("20.9 FCLASS qNaN",                            FCLASS_S, RNE, QNAN, 0, 0, 0, 64'h200, NONE);

        // Float -> integer (Table 28)
        flp_ref_chk("20.7 FCVT.W.S 1.0 exact",                     FCVT_W_S, RNE, ONE, 0, 0, 0, 64'h1, NONE);
        flp_ref_chk("20.7 FCVT.W.S 2.5 RNE -> 2, NX",              FCVT_W_S, RNE, 32'h40200000, 0, 0, 0, 64'h2, NX);
        flp_ref_chk("20.7 FCVT.W.S 2.5 RMM -> 3, NX",              FCVT_W_S, RMM, 32'h40200000, 0, 0, 0, 64'h3, NX);
        flp_ref_chk("20.7 FCVT.W.S 2.5 RUP -> 3, NX",              FCVT_W_S, RUP, 32'h40200000, 0, 0, 0, 64'h3, NX);
        flp_ref_chk("20.7 FCVT.W.S 2.5 RDN -> 2, NX",              FCVT_W_S, RDN, 32'h40200000, 0, 0, 0, 64'h2, NX);
        flp_ref_chk("20.7 FCVT.W.S -2.5 RDN -> -3 sign-extended",  FCVT_W_S, RDN, 32'hC0200000, 0, 0, 0, 64'hFFFFFFFFFFFFFFFD, NX);
        flp_ref_chk("20.7 FCVT.W.S -2.7 RTZ -> -2",                FCVT_W_S, RTZ, 32'hC02CCCCD, 0, 0, 0, 64'hFFFFFFFFFFFFFFFE, NX);
        flp_ref_chk("20.7 FCVT.W.S 2^31 -> 2^31-1, NV",            FCVT_W_S, RNE, 32'h4F000000, 0, 0, 0, 64'h000000007FFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.W.S -2^31 exact, sign-extended",    FCVT_W_S, RNE, 32'hCF000000, 0, 0, 0, 64'hFFFFFFFF80000000, NONE);
        flp_ref_chk("20.7 FCVT.W.S -(2^31+256) -> -2^31, NV",      FCVT_W_S, RNE, 32'hCF000001, 0, 0, 0, 64'hFFFFFFFF80000000, NV);
        flp_ref_chk("20.7 FCVT.W.S +inf -> 2^31-1, NV",            FCVT_W_S, RNE, PINF, 0, 0, 0, 64'h000000007FFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.W.S -inf -> -2^31, NV",             FCVT_W_S, RNE, NINF, 0, 0, 0, 64'hFFFFFFFF80000000, NV);
        flp_ref_chk("20.7 FCVT.W.S NaN -> 2^31-1, NV",             FCVT_W_S, RNE, QNAN, 0, 0, 0, 64'h000000007FFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.W.S -NaN pattern -> 2^31-1, NV",    FCVT_W_S, RNE, 32'hFFC00000, 0, 0, 0, 64'h000000007FFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.WU.S 0.4 RNE -> 0, NX",             FCVT_WU_S, RNE, 32'h3ECCCCCD, 0, 0, 0, 64'h0, NX);
        flp_ref_chk("20.7 FCVT.WU.S -0.4 RNE -> 0, NX only",       FCVT_WU_S, RNE, 32'hBECCCCCD, 0, 0, 0, 64'h0, NX);
        flp_ref_chk("20.7 FCVT.WU.S -0.4 RTZ -> 0, NX only",       FCVT_WU_S, RTZ, 32'hBECCCCCD, 0, 0, 0, 64'h0, NX);
        flp_ref_chk("20.7 FCVT.WU.S -0.4 RDN -> -1 out of range, NV", FCVT_WU_S, RDN, 32'hBECCCCCD, 0, 0, 0, 64'h0, NV);
        flp_ref_chk("20.7 FCVT.WU.S -0 -> 0, no flags",            FCVT_WU_S, RNE, NZ, 0, 0, 0, 64'h0, NONE);
        flp_ref_chk("20.7 FCVT.WU.S -1 -> 0, NV",                  FCVT_WU_S, RNE, NEG1, 0, 0, 0, 64'h0, NV);
        flp_ref_chk("20.7 FCVT.WU.S 2^32 -> 2^32-1 sign-extended, NV", FCVT_WU_S, RNE, 32'h4F800000, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.WU.S 2^31 exact sign-extended",     FCVT_WU_S, RNE, 32'h4F000000, 0, 0, 0, 64'hFFFFFFFF80000000, NONE);
        flp_ref_chk("20.7 FCVT.WU.S NaN -> 2^32-1, NV",            FCVT_WU_S, RNE, QNAN, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.WU.S -inf -> 0, NV",                FCVT_WU_S, RNE, NINF, 0, 0, 0, 64'h0, NV);
        flp_ref_chk("20.7 FCVT.L.S 2^31 valid (no saturation)",    FCVT_L_S, RNE, 32'h4F000000, 0, 0, 0, 64'h0000000080000000, NONE);
        flp_ref_chk("20.7 FCVT.L.S 1.5 RNE -> 2, NX",              FCVT_L_S, RNE, 32'h3FC00000, 0, 0, 0, 64'h2, NX);
        flp_ref_chk("20.7 FCVT.L.S -2^63 exact",                   FCVT_L_S, RNE, 32'hDF000000, 0, 0, 0, 64'h8000000000000000, NONE);
        flp_ref_chk("20.7 FCVT.L.S 2^63 -> 2^63-1, NV",            FCVT_L_S, RNE, 32'h5F000000, 0, 0, 0, 64'h7FFFFFFFFFFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.L.S -(2^63+2^40) -> -2^63, NV",     FCVT_L_S, RNE, 32'hDF000001, 0, 0, 0, 64'h8000000000000000, NV);
        flp_ref_chk("20.7 FCVT.L.S NaN -> 2^63-1, NV",             FCVT_L_S, RNE, QNAN, 0, 0, 0, 64'h7FFFFFFFFFFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.L.S -inf -> -2^63, NV",             FCVT_L_S, RNE, NINF, 0, 0, 0, 64'h8000000000000000, NV);
        flp_ref_chk("20.7 FCVT.LU.S 2^63 exact",                   FCVT_LU_S, RNE, 32'h5F000000, 0, 0, 0, 64'h8000000000000000, NONE);
        flp_ref_chk("20.7 FCVT.LU.S 2^64 -> 2^64-1, NV",           FCVT_LU_S, RNE, 32'h5F800000, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, NV);
        flp_ref_chk("20.7 FCVT.LU.S -1 -> 0, NV",                  FCVT_LU_S, RNE, NEG1, 0, 0, 0, 64'h0, NV);
        flp_ref_chk("20.7 FCVT.LU.S -0.4 RTZ -> 0, NX only",       FCVT_LU_S, RTZ, 32'hBECCCCCD, 0, 0, 0, 64'h0, NX);
        flp_ref_chk("20.7 FCVT.LU.S +inf -> 2^64-1, NV",           FCVT_LU_S, RNE, PINF, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, NV);

        // Integer -> float
        flp_ref_chk("20.7 FCVT.S.W -1 -> -1.0",                    FCVT_S_W, RNE, 0, 0, 0, 64'hFFFFFFFF, 64'hBF800000, NONE);
        flp_ref_chk("20.7 FCVT.S.W ignores upper 32 bits",         FCVT_S_W, RNE, 0, 0, 0, 64'hDEADBEEF00000001, 64'h3F800000, NONE);
        flp_ref_chk("20.7 FCVT.S.W 0 -> +0, no flags",             FCVT_S_W, RNE, 0, 0, 0, 64'h0, 64'h0, NONE);
        flp_ref_chk("20.7 FCVT.S.WU 2^32-1 RNE -> 2^32, NX",       FCVT_S_WU, RNE, 0, 0, 0, 64'hFFFFFFFF, 64'h4F800000, NX);
        flp_ref_chk("20.7 FCVT.S.WU 2^32-1 RTZ -> below 2^32, NX", FCVT_S_WU, RTZ, 0, 0, 0, 64'hFFFFFFFF, 64'h4F7FFFFF, NX);
        flp_ref_chk("20.7 FCVT.S.L 2^32+1 RNE -> 2^32, NX",        FCVT_S_L, RNE, 0, 0, 0, 64'h0000000100000001, 64'h4F800000, NX);
        flp_ref_chk("20.7 FCVT.S.L 2^32+1 RUP -> next up, NX",     FCVT_S_L, RUP, 0, 0, 0, 64'h0000000100000001, 64'h4F800001, NX);
        flp_ref_chk("20.7 FCVT.S.L -1 -> -1.0 (64-bit)",           FCVT_S_L, RNE, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, 64'hBF800000, NONE);
        flp_ref_chk("20.7 FCVT.S.L -2^63 exact",                   FCVT_S_L, RNE, 0, 0, 0, 64'h8000000000000000, 64'hDF000000, NONE);
        flp_ref_chk("20.7 FCVT.S.L -(2^63-1) RDN -> -2^63",                 FCVT_S_L, RDN, 0, 0, 0, 64'h8000000000000001, 64'hDF000000, NX);
        flp_ref_chk("20.7 FCVT.S.LU 2^64-1 RNE -> 2^64, NX",       FCVT_S_LU, RNE, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, 64'h5F800000, NX);
        flp_ref_chk("20.7 FCVT.S.LU 2^63 exact",                   FCVT_S_LU, RNE, 0, 0, 0, 64'h8000000000000000, 64'h5F000000, NONE);

        if(selftest_errors == 0)
            $display("flp_ref_selftest PASS: %0d vectors", selftest_count);
        else
            $error("flp_ref_selftest FAIL: %0d of %0d vectors", selftest_errors, selftest_count);
    endtask:flp_ref_selftest

endpackage:flp_ref_pkg
