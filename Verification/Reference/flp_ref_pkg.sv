// Used by riscv_iss_pkg, execute_predictor_pkg and the flp_item, flp_seq, flp_predictor and flp_subscriber packages via import.
package flp_ref_pkg;

    import shared_pkg::*;

    localparam int FW = FINAL_FLP_WIDTH;

    localparam int WIDE = 3200;

    typedef logic [WIDE-1:0] wide_t;

    typedef struct {
        bit          sign;
        bit          nan, snan, inf, zero;
        logic [52:0] m;
        int          e;
    } fp_t;

    // Returns the exponent width in bits of format f.
    function automatic int fp_ebits(flp_t f);
        if(f == SINGLE)
            return 8;
        return 11;
    endfunction:fp_ebits

    // Returns the fraction width in bits of format f.
    function automatic int fp_fbits(flp_t f);
        if(f == SINGLE)
            return 23;
        return 52;
    endfunction:fp_fbits

    // Returns the exponent bias of format f.
    function automatic int fp_bias(flp_t f);
        if(f == SINGLE)
            return 127;
        return 1023;
    endfunction:fp_bias

    // Returns the all-ones exponent field of format f (infinity or NaN).
    function automatic logic [63:0] fp_ones(flp_t f);
        return (64'd1 << fp_ebits(f)) - 64'd1;
    endfunction:fp_ones

    // Returns the mask of the value bits of format f.
    function automatic logic [63:0] fp_mask(flp_t f);
        return (64'd1 << (fp_ebits(f) + fp_fbits(f) + 1)) - 64'd1;
    endfunction:fp_mask

    // Packs sign, exponent and fraction fields into a format-f value.
    function automatic logic [63:0] fp_pack(flp_t f, bit sign, logic [63:0] expf, logic [63:0] frac);
        return (64'(sign) << (fp_ebits(f) + fp_fbits(f))) | (expf << fp_fbits(f)) | frac;
    endfunction:fp_pack

    // Returns the canonical NaN of format f.
    function automatic logic [63:0] canon_nan(flp_t f);
        return fp_pack(f, 1'b0, fp_ones(f), 64'd1 << (fp_fbits(f) - 1));
    endfunction:canon_nan

    // Returns the infinity of format f with the given sign.
    function automatic logic [63:0] fp_inf(flp_t f, bit sign);
        return fp_pack(f, sign, fp_ones(f), 64'd0);
    endfunction:fp_inf

    // Returns the zero of format f with the given sign.
    function automatic logic [63:0] fp_zero(flp_t f, bit sign);
        return fp_pack(f, sign, 64'd0, 64'd0);
    endfunction:fp_zero

    // Boxes a binary32 value into a binary64 container with all-ones upper bits.
    function automatic logic [63:0] nan_box(logic [31:0] s);
        return {32'hFFFFFFFF, s};
    endfunction:nan_box

    // Unboxes a NaN-boxed binary32, or returns the canonical binary32 NaN.
    function automatic logic [31:0] nan_unbox(logic [63:0] v);
        if(v[63:32] == 32'hFFFFFFFF)
            return v[31:0];
        return 32'(canon_nan(SINGLE));
    endfunction:nan_unbox

    // Unpacks a value of format f into sign, class flags, significand and exponent.
    function automatic fp_t unpack(flp_t f, logic [63:0] b);
        fp_t         u;
        int          eb, fb;
        logic [63:0] frac, ex;
        eb   = fp_ebits(f);
        fb   = fp_fbits(f);
        frac = b & ((64'd1 << fb) - 64'd1);
        ex   = (b >> fb) & fp_ones(f);
        u.sign = b[eb + fb];
        u.nan  = (ex == fp_ones(f)) && (frac != 0);
        u.snan = u.nan && !frac[fb-1];
        u.inf  = (ex == fp_ones(f)) && (frac == 0);
        u.zero = (ex == 0) && (frac == 0);
        if(ex == 0)
        begin
            u.m = 53'(frac);
            u.e = 1 - fp_bias(f) - fb;
        end
        else
        begin
            u.m = 53'(frac) | (53'd1 << fb);
            u.e = int'(ex) - fp_bias(f) - fb;
        end
        return u;
    endfunction:unpack

    // Returns the index one past the most significant set bit of v, or 0.
    function automatic int bit_length(wide_t v);
        for(int w = WIDE/64 - 1; w >= 0; w--)
        begin
            if(v[w*64 +: 64] != 0)
            begin
                for(int i = 63; i >= 0; i--)
                    if(v[w*64 + i])
                        return w*64 + i + 1;
            end
        end
        return 0;
    endfunction:bit_length


    // Round to q: n = rounded magnitude in units of 2^q; inex = discarded bits non-zero.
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
        // Selects the round-up decision for rm.
        case(rm)
            RTZ:     up = 1'b0;
            RDN:     up = (g | s) & sign;
            RUP:     up = (g | s) & ~sign;
            RMM:     up = g;
            default: up = g & (s | n[0]);
        endcase
        inex = g | s;
        n = n + up;
    endfunction:round_at

    // Rounds (-1)^sign * (mag + sticky) * 2^e to format f and sets NX, UF and OF in ff.
    function automatic logic [63:0] round_pack(flp_t f, bit sign, wide_t mag, int e, bit sticky,
                                               round_mode_t rm, output fflags_t ff);
        int          eb, fb, bias, emin;
        int          p, big_e, q, exp_field;
        wide_t       n, n2;
        bit          inex, inex2, tiny, to_inf;
        logic [63:0] frac_mask;
        eb        = fp_ebits(f);
        fb        = fp_fbits(f);
        bias      = fp_bias(f);
        emin      = 1 - bias;
        frac_mask = (64'd1 << fb) - 64'd1;
        ff    = '0;
        p     = bit_length(mag);
        big_e = (p - 1) + e;
        if(big_e < emin)
            q = emin - fb;
        else
            q = big_e - fb;
        round_at(sign, mag, e, sticky, rm, q, n, inex);
        tiny = 1'b0;
        if(big_e < emin)
        begin
            round_at(sign, mag, e, sticky, rm, big_e - fb, n2, inex2);
            tiny = !((big_e == emin - 1) && (n2 == (wide_t'(1) << (fb + 1))));
        end
        ff.NX = inex;
        ff.UF = tiny && inex;
        if(n == (wide_t'(1) << (fb + 1)))
        begin
            n = n >> 1;
            q = q + 1;
        end
        if(n < (wide_t'(1) << fb))
            return fp_pack(f, sign, 64'd0, 64'(n));
        exp_field = q + bias + fb;
        if(exp_field >= int'(fp_ones(f)))
        begin
            ff.OF = 1'b1;
            ff.NX = 1'b1;
            to_inf = (rm == RTZ) ? 1'b0 : (rm == RDN) ? sign : (rm == RUP) ? ~sign : 1'b1;
            if(to_inf)
                return fp_inf(f, sign);
            return fp_pack(f, sign, fp_ones(f) - 64'd1, frac_mask);
        end
        return fp_pack(f, sign, 64'(exp_field), 64'(n) & frac_mask);
    endfunction:round_pack

    // One exact sum of two non-zero finite terms (-1)^s * m * 2^e, rounded once.
    function automatic logic [63:0] add_terms(flp_t f, bit s1, wide_t m1, int e1, bit s2, wide_t m2, int e2,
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
            return fp_zero(f, (rm == RDN));
        end
        return round_pack(f, sign, mag, e, 1'b0, rm, ff);
    endfunction:add_terms

    // (-1)^NegProd * A*B + (-1)^NegAdd * C with one rounding; NoAdd = plain A*B.
    function automatic logic [63:0] fma_core(flp_t f, logic [63:0] ab, logic [63:0] bb, logic [63:0] cb,
                                             bit neg_prod, bit neg_add, bit no_add,
                                             round_mode_t rm, output fflags_t ff);
        fp_t         a, b, c;
        bit          sp, sc, inf_x_zero;
        logic [63:0] mag_mask;
        a  = unpack(f, ab);
        b  = unpack(f, bb);
        c  = unpack(f, cb);
        sp = a.sign ^ b.sign ^ neg_prod;
        sc = c.sign ^ neg_add;
        mag_mask = fp_mask(f) >> 1;
        ff = '0;
        inf_x_zero = (a.inf && b.zero) || (a.zero && b.inf);
        if(inf_x_zero)
        begin
            ff.NV = 1'b1;
            return canon_nan(f);
        end
        if(a.nan || b.nan || (!no_add && c.nan))
        begin
            ff.NV = a.snan || b.snan || (!no_add && c.snan);
            return canon_nan(f);
        end
        if(a.inf || b.inf)
        begin
            if(!no_add && c.inf && (sc != sp))
            begin
                ff.NV = 1'b1;
                return canon_nan(f);
            end
            return fp_inf(f, sp);
        end
        if(!no_add && c.inf)
            return fp_inf(f, sc);
        if(a.zero || b.zero)
        begin
            if(no_add)
                return fp_zero(f, sp);
            if(c.zero)
                return fp_zero(f, (sp == sc) ? sp : (rm == RDN));
            return fp_pack(f, sc, 64'd0, 64'd0) | (cb & mag_mask);
        end
        if(no_add || c.zero)
            return round_pack(f, sp, wide_t'(a.m) * wide_t'(b.m), a.e + b.e, 1'b0, rm, ff);
        return add_terms(f, sp, wide_t'(a.m) * wide_t'(b.m), a.e + b.e, sc, wide_t'(c.m), c.e, rm, ff);
    endfunction:fma_core

    // Divides two unpacked finite values and rounds the quotient to format f.
    function automatic logic [63:0] exact_div(flp_t f, fp_t a, fp_t b, round_mode_t rm, output fflags_t ff);
        localparam int K = 106;
        wide_t num, quo, rem;
        num = wide_t'(a.m) << K;
        quo = num / wide_t'(b.m);
        rem = num % wide_t'(b.m);
        return round_pack(f, a.sign ^ b.sign, quo, a.e - b.e - K, (rem != 0), rm, ff);
    endfunction:exact_div

    // Takes the square root of an unpacked finite value and rounds it to format f.
    function automatic logic [63:0] exact_sqrt(flp_t f, fp_t a, round_mode_t rm, output fflags_t ff);
        localparam int K = 64;
        wide_t m, root, bitv, rem;
        int    e, p;
        m = wide_t'(a.m);
        e = a.e;
        if(e % 2 != 0)
        begin
            m = m << 1;
            e = e - 1;
        end
        m = m << (2*K);
        root = '0;
        rem  = m;
        p    = bit_length(rem);
        if(p == 0)
            bitv = '0;
        else
            bitv = wide_t'(1) << ((p - 1) & ~1);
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
        return round_pack(f, 1'b0, root, (e - 2*K) / 2, (rem != 0), rm, ff);
    endfunction:exact_sqrt

    // Tells whether a is less than b, with NaN unordered and -0 equal to +0.
    function automatic bit fp_lt(flp_t f, fp_t a, fp_t b, logic [63:0] ab, logic [63:0] bb);
        logic [63:0] mag_mask;
        mag_mask = fp_mask(f) >> 1;
        if(a.nan || b.nan)
            return 1'b0;
        if(a.zero && b.zero)
            return 1'b0;
        if(a.sign != b.sign)
            return a.sign;
        if(a.sign)
            return ((ab & mag_mask) > (bb & mag_mask));
        return ((ab & mag_mask) < (bb & mag_mask));
    endfunction:fp_lt

    // Tests equality of two values, with NaN unordered and -0 equal to +0.
    function automatic bit fp_eq(flp_t f, fp_t a, fp_t b, logic [63:0] ab, logic [63:0] bb);
        if(a.nan || b.nan)
            return 1'b0;
        if(a.zero && b.zero)
            return 1'b1;
        return ((ab & fp_mask(f)) == (bb & fp_mask(f)));
    endfunction:fp_eq

    // FMIN/FMAX ordering: -0 is below +0
    function automatic bit fp_lt_signed_zero(flp_t f, fp_t a, fp_t b, logic [63:0] ab, logic [63:0] bb);
        if(a.zero && b.zero)
            return a.sign && !b.sign;
        return fp_lt(f, a, b, ab, bb);
    endfunction:fp_lt_signed_zero

    // Converts a float to a signed or unsigned integer with rounding and flags.
    function automatic logic [63:0] fcvt_to_int(flp_t f, logic [63:0] ab, round_mode_t rm, bit is_unsigned,
                                                bit is_long, output fflags_t ff);
        fp_t   a;
        wide_t n, maxpos, maxneg;
        bit    g, s, up, invalid;
        logic [63:0] r;
        int    bits, k;
        a    = unpack(f, ab);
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
            a.sign  = 1'b0;
        end
        else if(a.inf)
            invalid = 1'b1;
        else if(a.e >= 0)
        begin
            if(a.e > 70)
                invalid = 1'b1;
            else
                n = wide_t'(a.m) << a.e;
        end
        else if(-a.e > 60)
            s = (a.m != 0);
        else
        begin
            k = -a.e;
            n = wide_t'(a.m) >> k;
            g = 1'((wide_t'(a.m) >> (k - 1)) & 1);
            s = ((wide_t'(a.m) & ((wide_t'(1) << (k - 1)) - 1)) != 0);
        end
        if(!invalid)
        begin
            // Selects whether the discarded bits round the magnitude up under rm.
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

    // Converts an integer to format f; the W and WU forms use only the low 32 bits.
    function automatic logic [63:0] fcvt_from_int(flp_t f, logic [63:0] iv, bit is_unsigned, bit is_long,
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
            return 64'h0;
        return round_pack(f, sign, mag, 0, 1'b0, rm, ff);
    endfunction:fcvt_from_int

    // Converts a value between binary32 and binary64, rounding to the destination format.
    function automatic logic [63:0] fcvt_fp(flp_t src, flp_t dst, logic [63:0] ab, round_mode_t rm,
                                            output fflags_t ff);
        fp_t a;
        a  = unpack(src, ab);
        ff = '0;
        if(a.nan)
        begin
            ff.NV = a.snan;
            return canon_nan(dst);
        end
        if(a.inf)
            return fp_inf(dst, a.sign);
        if(a.zero)
            return fp_zero(dst, a.sign);
        return round_pack(dst, a.sign, wide_t'(a.m), a.e, 1'b0, rm, ff);
    endfunction:fcvt_fp

    // Converts a binary64 value to binary32.
    function automatic logic [63:0] fcvt_s_d(logic [63:0] ab, round_mode_t rm, output fflags_t ff);
        return fcvt_fp(DOUBLE, SINGLE, ab, rm, ff);
    endfunction:fcvt_s_d

    // Converts a binary32 value to binary64.
    function automatic logic [63:0] fcvt_d_s(logic [63:0] ab, round_mode_t rm, output fflags_t ff);
        return fcvt_fp(SINGLE, DOUBLE, ab, rm, ff);
    endfunction:fcvt_d_s

    // Returns the FCLASS result mask of a value.
    function automatic int fclass_fmt(flp_t f, input logic [63:0] bits);
        fp_t a;
        int  c;
        a = unpack(f, bits);
        c = 0;
        if(a.nan)
        begin
            if(a.snan)
                c = (1<<8);
            else
                c = (1<<9);
        end
        else if(a.inf)
            c = a.sign ? (1<<0) : (1<<7);
        else if(a.zero)
            c = a.sign ? (1<<3) : (1<<4);
        else if(a.m < (53'd1 << fp_fbits(f)))
            c = a.sign ? (1<<2) : (1<<5);
        else
            c = a.sign ? (1<<1) : (1<<6);
        return c;
    endfunction:fclass_fmt


    // Tells whether an FPU operation writes an integer result.
    function automatic bit is_int_op(fpu_operation_t operation);
        return operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S, FMV_X_S, FEQ_S, FLT_S, FLE_S, FCLASS_S};
    endfunction:is_int_op

    // Computes the result and accrued flags of one FPU operation in format f.
    function automatic void flp_ref_compute_fmt(
        input  flp_t                f,
        input  fpu_operation_t      operation,
        input  round_mode_t         round_mode,
        input  logic [63:0]         a,
        input  logic [63:0]         b,
        input  logic [63:0]         c,
        input  logic [63:0]         int_a,
        output fflags_t             ff,
        output logic [63:0]         res,
        output logic [63:0]         int_res
    );
        fp_t         fa, fb;
        round_mode_t rm;
        logic [63:0] one, sign_bit, mag_mask;
        fa  = unpack(f, a);
        fb  = unpack(f, b);
        rm  = (round_mode == DYN) ? RNE : round_mode;
        one      = fp_pack(f, 1'b0, 64'(fp_bias(f)), 64'd0);
        sign_bit = 64'd1 << (fp_ebits(f) + fp_fbits(f));
        mag_mask = fp_mask(f) >> 1;
        ff      = '0;
        res     = '0;
        int_res = '0;

        // Selects the result or integer result of an FPU operation.
        case(operation)
            FADD_S:    res = fma_core(f, a, one, b, 1'b0, 1'b0, 1'b0, rm, ff);
            FSUB_S:    res = fma_core(f, a, one, b, 1'b0, 1'b1, 1'b0, rm, ff);
            FMUL_S:    res = fma_core(f, a, b, 64'h0, 1'b0, 1'b0, 1'b1, rm, ff);
            FMADD_S:   res = fma_core(f, a, b, c, 1'b0, 1'b0, 1'b0, rm, ff);
            FMSUB_S:   res = fma_core(f, a, b, c, 1'b0, 1'b1, 1'b0, rm, ff);
            FNMSUB_S:  res = fma_core(f, a, b, c, 1'b1, 1'b0, 1'b0, rm, ff);
            FNMADD_S:  res = fma_core(f, a, b, c, 1'b1, 1'b1, 1'b0, rm, ff);
            FDIV_S: begin
                if(fa.nan || fb.nan)
                begin
                    res   = canon_nan(f);
                    ff.NV = fa.snan || fb.snan;
                end
                else if((fa.inf && fb.inf) || (fa.zero && fb.zero))
                begin
                    res   = canon_nan(f);
                    ff.NV = 1'b1;
                end
                else if(fb.zero)
                begin
                    res = fp_inf(f, fa.sign ^ fb.sign);
                    ff.DZ = !fa.inf;
                end
                else if(fa.inf)
                    res = fp_inf(f, fa.sign ^ fb.sign);
                else if(fa.zero || fb.inf)
                    res = fp_zero(f, fa.sign ^ fb.sign);
                else
                    res = exact_div(f, fa, fb, rm, ff);
            end
            FSQRT_S: begin
                if(fa.nan)
                begin
                    res   = canon_nan(f);
                    ff.NV = fa.snan;
                end
                else if(fa.zero)
                    res = a;
                else if(fa.sign)
                begin
                    res   = canon_nan(f);
                    ff.NV = 1'b1;
                end
                else if(fa.inf)
                    res = a;
                else
                    res = exact_sqrt(f, fa, rm, ff);
            end
            FSGNJ_S:   res = (a & mag_mask) | (b & sign_bit);
            FSGNJN_S:  res = (a & mag_mask) | (~b & sign_bit);
            FSGNJX_S:  res = (a & mag_mask) | ((a ^ b) & sign_bit);
            FMIN_S, FMAX_S: begin
                ff.NV = fa.snan || fb.snan;
                if(fa.nan && fb.nan)
                    res = canon_nan(f);
                else if(fa.nan)
                    res = b;
                else if(fb.nan)
                    res = a;
                else if(operation == FMIN_S)
                    res = fp_lt_signed_zero(f, fa, fb, a, b) ? a : b;
                else
                    res = fp_lt_signed_zero(f, fb, fa, b, a) ? a : b;
            end
            FCVT_W_S:  int_res = fcvt_to_int(f, a, rm, 1'b0, 1'b0, ff);
            FCVT_WU_S: int_res = fcvt_to_int(f, a, rm, 1'b1, 1'b0, ff);
            FCVT_L_S:  int_res = fcvt_to_int(f, a, rm, 1'b0, 1'b1, ff);
            FCVT_LU_S: int_res = fcvt_to_int(f, a, rm, 1'b1, 1'b1, ff);
            FMV_X_S: begin
                if(f == SINGLE)
                    int_res = {{32{a[31]}}, a[31:0]};
                else
                    int_res = a;
            end
            FEQ_S: begin
                int_res = 64'(fp_eq(f, fa, fb, a, b));
                ff.NV   = fa.snan || fb.snan;
            end
            FLT_S: begin
                int_res = 64'(fp_lt(f, fa, fb, a, b));
                ff.NV   = fa.nan || fb.nan;
            end
            FLE_S: begin
                int_res = 64'(fp_lt(f, fa, fb, a, b) || fp_eq(f, fa, fb, a, b));
                ff.NV   = fa.nan || fb.nan;
            end
            FCLASS_S:  int_res = 64'(fclass_fmt(f, a));
            FCVT_S_W:  res = fcvt_from_int(f, int_a, 1'b0, 1'b0, rm, ff);
            FCVT_S_WU: res = fcvt_from_int(f, int_a, 1'b1, 1'b0, rm, ff);
            FCVT_S_L:  res = fcvt_from_int(f, int_a, 1'b0, 1'b1, rm, ff);
            FCVT_S_LU: res = fcvt_from_int(f, int_a, 1'b1, 1'b1, rm, ff);
            FMV_S_X: begin
                if(f == SINGLE)
                    res = 64'(int_a[31:0]);
                else
                    res = int_a;
            end
            default: ;
        endcase
        res = res & fp_mask(f);
    endfunction:flp_ref_compute_fmt

    // Computes the result and accrued flags in the build format FINAL_PRECISION.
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
        logic [63:0] res64;
        flp_ref_compute_fmt(FINAL_PRECISION, operation, round_mode, 64'(a), 64'(b), 64'(c), int_a,
                            ff, res64, int_res);
        res = res64[FW-1:0];
    endfunction:flp_ref_compute

    int selftest_count;
    int selftest_errors;

    // Checks one vector in format f against the expected result and flags.
    task automatic flp_ref_chk_fmt(string rule, flp_t f, fpu_operation_t op, round_mode_t rm, logic [63:0] a,
                       logic [63:0] b, logic [63:0] c, logic [63:0] int_a, logic [63:0] exp_val, logic [4:0] exp_ff);
        fflags_t     ff;
        logic [63:0] res;
        logic [63:0] ires, got;
        flp_ref_compute_fmt(f, op, rm, a, b, c, int_a, ff, res, ires);
        if(is_int_op(op))
            got = ires;
        else
            got = res;
        selftest_count++;
        if(got !== exp_val || ff !== exp_ff)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [%s] fmt=%s op=%s rm=%s a=%h b=%h c=%h ia=%h : got %h ff=%b, want %h ff=%b",
                   rule, f.name(), op.name(), rm.name(), a, b, c, int_a, got, ff, exp_val, exp_ff);
        end
    endtask: flp_ref_chk_fmt

    // Checks one binary32 vector.
    task automatic flp_ref_chk(string rule, fpu_operation_t op, round_mode_t rm, logic [31:0] a, logic [31:0] b,
                       logic [31:0] c, logic [63:0] int_a, logic [63:0] exp_val, logic [4:0] exp_ff);
        flp_ref_chk_fmt(rule, SINGLE, op, rm, 64'(a), 64'(b), 64'(c), int_a, exp_val, exp_ff);
    endtask: flp_ref_chk

    // Checks one FCVT.S.D or FCVT.D.S vector.
    task automatic flp_ref_chk_cvt(string rule, bit to_single, round_mode_t rm, logic [63:0] a,
                       logic [63:0] exp_val, logic [4:0] exp_ff);
        fflags_t     ff;
        logic [63:0] got;
        if(to_single)
            got = fcvt_s_d(a, rm, ff);
        else
            got = fcvt_d_s(a, rm, ff);
        selftest_count++;
        if(got !== exp_val || ff !== exp_ff)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [%s] cvt to_single=%0d rm=%s a=%h : got %h ff=%b, want %h ff=%b",
                   rule, to_single, rm.name(), a, got, ff, exp_val, exp_ff);
        end
    endtask: flp_ref_chk_cvt

    // Runs the self-test vectors and reports the number of failures.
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

        flp_ref_chk("20.7 FSGNJ 1,-1 -> -1",                       FSGNJ_S,  RNE, ONE, NEG1, 0, 0, 64'hBF800000, NONE);
        flp_ref_chk("20.7 FSGNJN 1,-1 -> 1",                       FSGNJN_S, RNE, ONE, NEG1, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.7 FSGNJX -1,-1 -> 1",                      FSGNJX_S, RNE, NEG1, NEG1, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.7 FSGNJ keeps sNaN payload, no NV",        FSGNJ_S,  RNE, SNAN, PZ, 0, 0, 64'h7F800001, NONE);
        flp_ref_chk("20.8 FMV.X.W sign-extends (RV64)",            FMV_X_S, RNE, 32'h80000000, 0, 0, 0, 64'hFFFFFFFF80000000, NONE);
        flp_ref_chk("20.8 FMV.X.W positive",                       FMV_X_S, RNE, 32'h3F800000, 0, 0, 0, 64'h000000003F800000, NONE);
        flp_ref_chk("20.8 FMV.W.X takes low 32 bits",              FMV_S_X, RNE, 0, 0, 0, 64'h123456789ABCDEF0, 64'h9ABCDEF0, NONE);

        flp_ref_chk("20.6 FMIN -0 < +0 -> -0",                     FMIN_S, RNE, PZ, NZ, 0, 0, 64'h80000000, NONE);
        flp_ref_chk("20.6 FMAX -0 < +0 -> +0",                     FMAX_S, RNE, NZ, PZ, 0, 0, 64'h00000000, NONE);
        flp_ref_chk("20.6 FMIN 1,2 -> 1",                          FMIN_S, RNE, ONE, TWO, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMAX -1,-2 -> -1",                       FMAX_S, RNE, NEG1, 32'hC0000000, 0, 0, 64'hBF800000, NONE);
        flp_ref_chk("20.6 FMIN qNaN,1 -> 1, no NV",                FMIN_S, RNE, QNAN, ONE, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMAX 1,qNaN -> 1, no NV",                FMAX_S, RNE, ONE, QNAN, 0, 0, 64'h3F800000, NONE);
        flp_ref_chk("20.6 FMIN sNaN,1 -> 1, NV",                   FMIN_S, RNE, SNAN, ONE, 0, 0, 64'h3F800000, NV);
        flp_ref_chk("20.6 FMIN qNaN,qNaN -> canonical NaN",        FMIN_S, RNE, 32'h7FC00001, QNAN, 0, 0, 64'h7FC00000, NONE);
        flp_ref_chk("20.6 FMAX sNaN,sNaN -> canonical NaN, NV",    FMAX_S, RNE, SNAN, SNAN, 0, 0, 64'h7FC00000, NV);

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

        flp_ref_chk_fmt("21.4 FADD.D 1+2=3",                       DOUBLE, FADD_S, RNE, 64'h3FF0000000000000, 64'h4000000000000000, 0, 0, 64'h4008000000000000, NONE);
        flp_ref_chk_fmt("20.2 FADD.D OF RNE max+max -> inf",       DOUBLE, FADD_S, RNE, 64'h7FEFFFFFFFFFFFFF, 64'h7FEFFFFFFFFFFFFF, 0, 0, 64'h7FF0000000000000, OF | NX);
        flp_ref_chk_fmt("20.2 FADD.D OF RTZ max+max -> max finite", DOUBLE, FADD_S, RTZ, 64'h7FEFFFFFFFFFFFFF, 64'h7FEFFFFFFFFFFFFF, 0, 0, 64'h7FEFFFFFFFFFFFFF, OF | NX);
        flp_ref_chk_fmt("20.3 FSUB.D inf-inf -> canonical NaN, NV", DOUBLE, FSUB_S, RNE, 64'h7FF0000000000000, 64'h7FF0000000000000, 0, 0, 64'h7FF8000000000000, NV);
        flp_ref_chk_fmt("20.3 FADD.D sNaN+1 -> canonical NaN, NV",  DOUBLE, FADD_S, RNE, 64'h7FF0000000000001, 64'h3FF0000000000000, 0, 0, 64'h7FF8000000000000, NV);
        flp_ref_chk_fmt("20.2 FMUL.D UF RNE minsub*0.5 -> 0",      DOUBLE, FMUL_S, RNE, 64'h0000000000000001, 64'h3FE0000000000000, 0, 0, 64'h0, UF | NX);
        flp_ref_chk_fmt("20.2 FMUL.D UF RUP minsub*0.5 -> minsub", DOUBLE, FMUL_S, RUP, 64'h0000000000000001, 64'h3FE0000000000000, 0, 0, 64'h1, UF | NX);
        flp_ref_chk_fmt("20.2 FMUL.D tininess after rounding: RNE reaches 2^-1022 -> NX only",
            DOUBLE, FMUL_S, RNE, 64'h3FF0000000000001, 64'h000FFFFFFFFFFFFF, 0, 0, 64'h0010000000000000, NX);
        flp_ref_chk_fmt("21.4 FDIV.D subnormal dividend RNE", DOUBLE, FDIV_S, RNE, 64'h1, 64'h0018000000000000, 0, 0, 64'h3CA5555555555555, NX);
        flp_ref_chk_fmt("21.4 FDIV.D subnormal dividend RUP", DOUBLE, FDIV_S, RUP, 64'h1, 64'h0018000000000000, 0, 0, 64'h3CA5555555555556, NX);
        flp_ref_chk_fmt("20.2 FDIV.D 1/3 RNE",                     DOUBLE, FDIV_S, RNE, 64'h3FF0000000000000, 64'h4008000000000000, 0, 0, 64'h3FD5555555555555, NX);
        flp_ref_chk_fmt("20.2 FDIV.D 1/3 RUP",                     DOUBLE, FDIV_S, RUP, 64'h3FF0000000000000, 64'h4008000000000000, 0, 0, 64'h3FD5555555555556, NX);
        flp_ref_chk_fmt("20.2 FDIV.D 1/0 -> inf, DZ",              DOUBLE, FDIV_S, RNE, 64'h3FF0000000000000, 64'h0, 0, 0, 64'h7FF0000000000000, DZ);
        flp_ref_chk_fmt("20.2 FSQRT.D 2 RNE",                      DOUBLE, FSQRT_S, RNE, 64'h4000000000000000, 0, 0, 0, 64'h3FF6A09E667F3BCD, NX);
        flp_ref_chk_fmt("20.2 FSQRT.D 4 = 2",                      DOUBLE, FSQRT_S, RNE, 64'h4010000000000000, 0, 0, 0, 64'h4000000000000000, NONE);
        flp_ref_chk_fmt("20.6 FMADD.D 2*3+1 = 7",                  DOUBLE, FMADD_S, RNE, 64'h4000000000000000, 64'h4008000000000000, 64'h3FF0000000000000, 0, 64'h401C000000000000, NONE);
        flp_ref_chk_fmt("20.7 FSGNJN.D 1,-1 -> 1",                 DOUBLE, FSGNJN_S, RNE, 64'h3FF0000000000000, 64'hBFF0000000000000, 0, 0, 64'h3FF0000000000000, NONE);
        flp_ref_chk_fmt("20.6 FMIN.D -0 < +0 -> -0",               DOUBLE, FMIN_S, RNE, 64'h0, 64'h8000000000000000, 0, 0, 64'h8000000000000000, NONE);
        flp_ref_chk_fmt("20.6 FMAX.D qNaN,1 -> 1, no NV",          DOUBLE, FMAX_S, RNE, 64'h7FF8000000000000, 64'h3FF0000000000000, 0, 0, 64'h3FF0000000000000, NONE);
        flp_ref_chk_fmt("20.8 FLT.D qNaN,1 -> 0, NV",              DOUBLE, FLT_S, RNE, 64'h7FF8000000000000, 64'h3FF0000000000000, 0, 0, 64'h0, NV);
        flp_ref_chk_fmt("20.8 FEQ.D -0,+0 -> 1",                   DOUBLE, FEQ_S, RNE, 64'h8000000000000000, 64'h0, 0, 0, 64'h1, NONE);
        flp_ref_chk_fmt("20.9 FCLASS.D -subnormal",                DOUBLE, FCLASS_S, RNE, 64'h8000000000000001, 0, 0, 0, 64'h004, NONE);
        flp_ref_chk_fmt("20.9 FCLASS.D +inf",                      DOUBLE, FCLASS_S, RNE, 64'h7FF0000000000000, 0, 0, 0, 64'h080, NONE);
        flp_ref_chk_fmt("20.9 FCLASS.D sNaN",                      DOUBLE, FCLASS_S, RNE, 64'h7FF0000000000001, 0, 0, 0, 64'h100, NONE);
        flp_ref_chk_fmt("20.7 FCVT.W.D 2^31 -> 2^31-1, NV",        DOUBLE, FCVT_W_S, RNE, 64'h41E0000000000000, 0, 0, 0, 64'h000000007FFFFFFF, NV);
        flp_ref_chk_fmt("20.7 FCVT.W.D -2.5 RDN -> -3, NX",        DOUBLE, FCVT_W_S, RDN, 64'hC004000000000000, 0, 0, 0, 64'hFFFFFFFFFFFFFFFD, NX);
        flp_ref_chk_fmt("20.7 FCVT.W.D -2^31 exact",               DOUBLE, FCVT_W_S, RNE, 64'hC1E0000000000000, 0, 0, 0, 64'hFFFFFFFF80000000, NONE);
        flp_ref_chk_fmt("20.7 FCVT.L.D 2^63 -> 2^63-1, NV",        DOUBLE, FCVT_L_S, RNE, 64'h43E0000000000000, 0, 0, 0, 64'h7FFFFFFFFFFFFFFF, NV);
        flp_ref_chk_fmt("20.7 FCVT.LU.D 2^64 -> 2^64-1, NV",       DOUBLE, FCVT_LU_S, RNE, 64'h43F0000000000000, 0, 0, 0, 64'hFFFFFFFFFFFFFFFF, NV);
        flp_ref_chk_fmt("20.7 FCVT.LU.D 2^63 exact",               DOUBLE, FCVT_LU_S, RNE, 64'h43E0000000000000, 0, 0, 0, 64'h8000000000000000, NONE);
        flp_ref_chk_fmt("20.7 FCVT.D.W -1 -> -1.0",                DOUBLE, FCVT_S_W, RNE, 0, 0, 0, 64'hFFFFFFFF, 64'hBFF0000000000000, NONE);
        flp_ref_chk_fmt("20.7 FCVT.D.WU 2^32-1 exact",             DOUBLE, FCVT_S_WU, RNE, 0, 0, 0, 64'hFFFFFFFF, 64'h41EFFFFFFFE00000, NONE);
        flp_ref_chk_fmt("20.7 FCVT.D.L 2^63-1 RNE -> 2^63, NX",    DOUBLE, FCVT_S_L, RNE, 0, 0, 0, 64'h7FFFFFFFFFFFFFFF, 64'h43E0000000000000, NX);
        flp_ref_chk_fmt("20.7 FCVT.D.L 2^63-1 RTZ -> below 2^63",  DOUBLE, FCVT_S_L, RTZ, 0, 0, 0, 64'h7FFFFFFFFFFFFFFF, 64'h43DFFFFFFFFFFFFF, NX);
        flp_ref_chk_fmt("21.2 FMV.X.D copies 64 bits",             DOUBLE, FMV_X_S, RNE, 64'h8000000000000001, 0, 0, 0, 64'h8000000000000001, NONE);
        flp_ref_chk_fmt("21.2 FMV.D.X copies 64 bits",             DOUBLE, FMV_S_X, RNE, 0, 0, 0, 64'h123456789ABCDEF0, 64'h123456789ABCDEF0, NONE);

        selftest_count++;
        if(nan_box(32'h3F800000) !== 64'hFFFFFFFF3F800000)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [21.2 nan_box]");
        end
        selftest_count++;
        if(nan_unbox(64'hFFFFFFFF3F800000) !== 32'h3F800000)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [21.2 nan_unbox boxed]");
        end
        selftest_count++;
        if(nan_unbox(64'h000000003F800000) !== 32'h7FC00000 || nan_unbox(64'hFFFFFFFE3F800000) !== 32'h7FC00000)
        begin
            selftest_errors++;
            $error("flp_ref_selftest FAIL [21.2 nan_unbox not boxed -> canonical NaN]");
        end

        flp_ref_chk_cvt("21.5 FCVT.S.D largest S subnormal", 1'b1, RNE, 64'h380FFFFFC0000000, 64'h007FFFFF, NONE);
        flp_ref_chk_cvt("20.2 FCVT.S.D tiny midpoint",       1'b1, RNE, 64'h380FFFFFE0000000, 64'h00800000, UF | NX);
        flp_ref_chk_cvt("20.2 FCVT.S.D rounds to normal",    1'b1, RNE, 64'h380FFFFFF0000000, 64'h00800000, NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 1.0 exact",                 1'b1, RNE, 64'h3FF0000000000000, 64'h3F800000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.S.D 0.1 RNE, NX",               1'b1, RNE, 64'h3FB999999999999A, 64'h3DCCCCCD, NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 0.1 RUP, NX",               1'b1, RUP, 64'h3FB999999999999A, 64'h3DCCCCCD, NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 0.1 RDN, NX",               1'b1, RDN, 64'h3FB999999999999A, 64'h3DCCCCCC, NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D max double RNE -> inf, OF|NX", 1'b1, RNE, 64'h7FEFFFFFFFFFFFFF, 64'h7F800000, OF | NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D max double RTZ -> max finite", 1'b1, RTZ, 64'h7FEFFFFFFFFFFFFF, 64'h7F7FFFFF, OF | NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 2^-1074 RNE -> 0, UF|NX",   1'b1, RNE, 64'h0000000000000001, 64'h0, UF | NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 2^-1074 RUP -> minsub, UF|NX", 1'b1, RUP, 64'h0000000000000001, 64'h1, UF | NX);
        flp_ref_chk_cvt("21.5 FCVT.S.D 2^-149 exact subnormal, no UF", 1'b1, RNE, 64'h36A0000000000000, 64'h1, NONE);
        flp_ref_chk_cvt("21.5 FCVT.S.D sNaN -> canonical NaN, NV", 1'b1, RNE, 64'h7FF0000000000001, 64'h7FC00000, NV);
        flp_ref_chk_cvt("21.5 FCVT.S.D qNaN -> canonical NaN, no NV", 1'b1, RNE, 64'hFFF8000000000123, 64'h7FC00000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.S.D -inf",                      1'b1, RNE, 64'hFFF0000000000000, 64'hFF800000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.S.D -0",                        1'b1, RNE, 64'h8000000000000000, 64'h80000000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.D.S 1.0 exact",                 1'b0, RNE, 64'h3F800000, 64'h3FF0000000000000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.D.S min subnormal exact",       1'b0, RTZ, 64'h00000001, 64'h36A0000000000000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.D.S -inf",                      1'b0, RNE, 64'hFF800000, 64'hFFF0000000000000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.D.S sNaN -> canonical NaN, NV", 1'b0, RNE, 64'h7F800001, 64'h7FF8000000000000, NV);
        flp_ref_chk_cvt("21.5 FCVT.D.S qNaN -> canonical NaN, no NV", 1'b0, RNE, 64'hFFC00123, 64'h7FF8000000000000, NONE);
        flp_ref_chk_cvt("21.5 FCVT.D.S +0",                        1'b0, RNE, 64'h0, 64'h0, NONE);


        if(selftest_errors == 0)
            $display("flp_ref_selftest PASS: %0d vectors", selftest_count);
        else
            $error("flp_ref_selftest FAIL: %0d of %0d vectors", selftest_errors, selftest_count);
    endtask:flp_ref_selftest

endpackage:flp_ref_pkg
