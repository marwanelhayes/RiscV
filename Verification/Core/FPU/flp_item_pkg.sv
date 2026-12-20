// Used by flp_test_pkg, flp_subscriber_pkg, flp_driver_pkg, flp_seq_pkg, flp_interface, flp_predictor_pkg, flp_monitor_pkg, flp_agent_pkg and flp_scoreboard_pkg.
package flp_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import flp_ref_pkg::*;

    localparam int FLEN = 64;

    typedef enum int {K_RANDOM, K_SPECIAL, K_FMA_SIGN, K_FCVT_BOUND, K_TININESS, K_FCVT_FP} flp_kind_t;

    // Operand usage per instruction.
    function automatic bit reads_fpr_a(fpu_operation_t op);
        return !(op inside {FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU, FMV_S_X, NOOPERATION});
    endfunction:reads_fpr_a

    // rs2 is an FPR operand
    function automatic bit reads_fpr_b(fpu_operation_t op);
        return op inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                          FEQ_S, FLT_S, FLE_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
    endfunction:reads_fpr_b

    // rs3 is an FPR operand
    function automatic bit reads_fpr_c(fpu_operation_t op);
        return op inside {FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S};
    endfunction:reads_fpr_c

    // A single operand is NaN-unboxed; FMV.X.W moves the low 32 bits raw.
    function automatic bit unboxes_a(fpu_operation_t op);
        return reads_fpr_a(op) && op != FMV_X_S;
    endfunction:unboxes_a

    // Format of the rs1 FPR operand
    function automatic flp_t src_fmt(fpu_operation_t op, flp_t fmt);
        if(op == FCVT_S_D)
            return DOUBLE;
        if(op == FCVT_D_S)
            return SINGLE;
        return fmt;
    endfunction:src_fmt

    // Used by flp_test_pkg, flp_subscriber_pkg, flp_driver_pkg, flp_seq_pkg, flp_interface, flp_predictor_pkg, flp_monitor_pkg, flp_agent_pkg and flp_scoreboard_pkg.
    class flp_item extends uvm_sequence_item;

        `uvm_object_utils(flp_item)

        // Constructs the flp_item object with its name.
        function new (string name = "flp_item");
            super.new(name);
        endfunction: new

        rand logic                            rst;
        rand logic                            valid;
        rand logic                            hold;
        rand logic [FLEN-1:0]                 InA;
        rand logic [FLEN-1:0]                 InB;
        rand logic [FLEN-1:0]                 InC;
        rand logic [FINAL_DATA_WIDTH-1:0]     IntA;
        rand flp_t                            Fmt;
        rand round_mode_t                     round_mode;
        rand fpu_operation_t                  operation;
        rand flp_kind_t                       kind;

        logic                                 accept;
        int                                   held;
        logic                                 busy;
        logic                                 done;
        logic [FLEN-1:0]                      Result;
        logic [FINAL_DATA_WIDTH-1:0]          IntResult;
        fflags_t                              Fflags;

        constraint LowResetProb { rst   dist {0:=5,1:=1000}; }
        constraint ValidInputs  { valid dist {0:=5,1:=1000}; }
        constraint HoldProb     { hold  dist {0:=70,1:=30}; }
        constraint FmtProb      { Fmt   dist {SINGLE:=1, DOUBLE:=1}; }
        constraint KindProb     { kind dist {K_RANDOM:=35, K_SPECIAL:=20, K_FMA_SIGN:=15, K_FCVT_BOUND:=10, K_TININESS:=10, K_FCVT_FP:=10}; }
        constraint FcvtFpFmt    { (operation == FCVT_S_D) -> Fmt == SINGLE;
                                  (operation == FCVT_D_S) -> Fmt == DOUBLE; }
        constraint Rv64Only     { FINAL_DATA_WIDTH == 64 || !(operation inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU}); }
        constraint Rv64DMove    { FINAL_DATA_WIDTH == 64 || !(Fmt == DOUBLE && operation inside {FMV_X_S, FMV_S_X}); }
        constraint FmaKind      { (kind == K_FMA_SIGN) -> operation inside {FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}; }
        constraint FcvtKind     { (kind == K_FCVT_BOUND) -> operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S,
                                                                              FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU}; }
        constraint FcvtFpKind   { (kind == K_FCVT_FP) -> operation inside {FCVT_S_D, FCVT_D_S}; }
        constraint TinyKind     { (kind == K_TININESS) -> operation inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S,
                                                                            FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}; }

        // Mask of the fraction field of format f
        static function logic [63:0] fmask(flp_t f);
            return (64'd1 << fp_fbits(f)) - 64'd1;
        endfunction:fmask

        // Fraction random bits of format f
        static function logic [63:0] rand_frac(flp_t f);
            return {$urandom, $urandom} & fmask(f);
        endfunction:rand_frac

        // Printable value of a format-f pattern
        static function real to_real(flp_t f, logic [63:0] v);
            if(f == SINGLE)
                return real'($bitstoshortreal(v[31:0]));
            return $bitstoreal(v);
        endfunction:to_real

        // One value from the IEEE special classes in format f.
        static function logic [63:0] special_value(flp_t f);
            logic        s;
            logic [63:0] top;
            s   = 1'($urandom_range(0, 1));
            top = 64'd1 << (fp_fbits(f) - 1);
            // Selects a special value class for the format, such as zero, infinity or NaN.
            case($urandom_range(0, 9))
                0: return fp_zero(f, s);
                1: return fp_inf(f, s);
                2: return fp_pack(f, s, fp_ones(f), top | (rand_frac(f) & (top - 64'd1)));
                3: return fp_pack(f, s, fp_ones(f), (rand_frac(f) & (top - 64'd1)) | 64'd1);
                4: return fp_pack(f, s, 64'd0, rand_frac(f) | 64'd1);
                5: return fp_pack(f, s, fp_ones(f) - 64'd1, fmask(f));
                6: return fp_pack(f, s, 64'd1, 64'd0);
                7: return fp_pack(f, s, 64'(fp_bias(f)), 64'd0);
                default: return fp_pack(f, s, 64'($urandom_range(fp_bias(f) - 17, fp_bias(f) + 13)), rand_frac(f));
            endcase
        endfunction:special_value

        // Float values at the integer-conversion limits: exact power of two, one ulp either side
        static function logic [63:0] fcvt_bound_value(flp_t f);
            logic [63:0] p;
            logic        s;
            int          bias;
            bias = fp_bias(f);
            // Selects a boundary value for an FP to integer conversion.
            case($urandom_range(0, 5))
                0: p = fp_pack(f, 1'b0, 64'(bias + 31), 64'd0);
                1: p = fp_pack(f, 1'b0, 64'(bias + 32), 64'd0);
                2: p = fp_pack(f, 1'b0, 64'(bias + 63), 64'd0);
                3: p = fp_pack(f, 1'b0, 64'(bias + 64), 64'd0);
                4: p = fp_pack(f, 1'b0, 64'(bias - 1), 64'd0);
                default: p = fp_pack(f, 1'b0, 64'(bias), 64'd1 << (fp_fbits(f) - 1))
                             + 64'($urandom_range(0, 3)) * (64'd1 << (fp_fbits(f) - 1));
            endcase
            s = 1'($urandom_range(0, 1));
            if($urandom_range(0, 2) == 0)
                p = p + 64'($urandom_range(0, 2)) - 64'd1;
            return p | (64'(s) << (fp_ebits(f) + fp_fbits(f)));
        endfunction:fcvt_bound_value

        // FCVT.S.D / FCVT.D.S source operand.
        static function logic [63:0] fcvt_fp_value(fpu_operation_t op);
            logic s;
            int   bias;
            s = 1'($urandom_range(0, 1));
            if(op == FCVT_D_S)
            begin
                // Selects a source value for the FCVT_D_S conversion.
                case($urandom_range(0, 3))
                    0, 1:    return special_value(SINGLE);
                    2:       return fp_pack(SINGLE, s, 64'd0, rand_frac(SINGLE) | 64'd1);
                    default: return fp_pack(SINGLE, s, 64'($urandom_range(0, 254)), rand_frac(SINGLE));
                endcase
            end
            bias = fp_bias(DOUBLE);
            // Selects a source value for the remaining FP to FP conversions.
            case($urandom_range(0, 8))
                0: return special_value(DOUBLE);
                1: return fp_pack(DOUBLE, s, 64'($urandom_range(bias - 150, bias - 126)), rand_frac(DOUBLE));
                2: return fp_pack(DOUBLE, s, 64'($urandom_range(bias - 127, bias - 125)), rand_frac(DOUBLE));
                3: return fp_pack(DOUBLE, s, 64'($urandom_range(bias + 126, bias + 130)), rand_frac(DOUBLE));
                4: return fp_pack(DOUBLE, s, 64'($urandom_range(bias - 150, bias + 127)),
                                  (rand_frac(DOUBLE) & ~64'h1FFFFFFF) | 64'h10000000) + 64'($urandom_range(0, 2)) - 64'd1;
                5: return fp_pack(DOUBLE, s, 64'(bias + 127), rand_frac(DOUBLE));
                6: return fp_pack(DOUBLE, s, 64'($urandom_range(bias - 126, bias + 127)), rand_frac(DOUBLE));
                7: return fp_pack(DOUBLE, s, 64'(bias - 127), 64'hFFFFFE0000000 | (64'd1 << $urandom_range(0, 27)));
                default: return {$urandom, $urandom};
            endcase
        endfunction:fcvt_fp_value

        // Integers at the 32/64-bit edges
        static function logic [63:0] int_bound_value();
            // Selects an integer boundary value for the conversion.
            case($urandom_range(0, 9))
                0: return 64'h0;
                1: return 64'h1;
                2: return 64'hFFFFFFFFFFFFFFFF;
                3: return 64'h000000007FFFFFFF;
                4: return 64'h0000000080000000;
                5: return 64'h00000000FFFFFFFF;
                6: return 64'h0000000100000000;
                7: return 64'h7FFFFFFFFFFFFFFF;
                8: return 64'h8000000000000000;
                default: return {$urandom, $urandom} >> $urandom_range(0, 63);
            endcase
        endfunction:int_bound_value

        // A binary32 operand in a 64-bit register: NaN-boxed (upper word all ones) 7 times in 8, else a
        static function logic [63:0] box_operand(flp_t f, logic [63:0] v);
            logic [31:0] upper;
            if(f == DOUBLE)
                return v;
            if($urandom_range(0, 7) != 0)
                return nan_box(v[31:0]);
            // Selects an unboxing pattern for the upper bits of a single-precision operand.
            case($urandom_range(0, 2))
                0:       upper = 32'h0;
                1:       upper = 32'h7FFFFFFF;
                default: upper = $urandom;
            endcase
            if(&upper)
                upper[$urandom_range(0, 31)] = 1'b0;
            return {upper, v[31:0]};
        endfunction:box_operand

        // Format of rs1 for this item
        function flp_t a_fmt();
            return src_fmt(operation, Fmt);
        endfunction:a_fmt

        // Apply the box / not boxed choice to the operands (after the operands are chosen)
        function void rebox();
            InA = box_operand(a_fmt(), InA);
            InB = box_operand(Fmt, InB);
            InC = box_operand(Fmt, InC);
        endfunction:rebox

        // Derives the operand values and boxing for the stimulus kind after randomization.
        function void post_randomize();
            int unsigned k;
            logic        s;
            logic        sb;
            flp_t        af;
            af = a_fmt();
            // Selects the operand pattern for the stimulus kind.
            case(kind)
                K_SPECIAL:
                begin
                    InA = special_value(af);
                    InB = special_value(Fmt);
                    InC = special_value(Fmt);
                end
                K_FMA_SIGN:
                begin
                    InA = special_value(Fmt);
                    InB = special_value(Fmt);
                    InC = special_value(Fmt);
                    if($urandom_range(0, 99) < 25)
                    begin
                        InB = fp_pack(Fmt, 1'b0, 64'(fp_bias(Fmt)), 64'd0);
                        InC = InA ^ (64'($urandom_range(0, 1)) << (fp_ebits(Fmt) + fp_fbits(Fmt)));
                    end
                end
                K_FCVT_BOUND:
                begin
                    InA  = fcvt_bound_value(Fmt);
                    IntA = FINAL_DATA_WIDTH'(int_bound_value());
                end
                K_FCVT_FP:
                begin
                    InA = fcvt_fp_value(operation);
                end
                K_TININESS:
                begin
                    k  = $urandom_range(0, 50);
                    s  = 1'($urandom_range(0, 1));
                    sb = 1'($urandom_range(0, 1));
                    // Selects the operand adjustment for the operation.
                    case(operation)
                        FMUL_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S:
                        begin
                            InA = fp_pack(Fmt, s, 64'(fp_bias(Fmt)), 64'(k + 1));
                            InB = fp_pack(Fmt, s ^ sb, 64'd0, fmask(Fmt) - 64'(k));
                            InC = fp_pack(Fmt, 1'($urandom_range(0, 1)), 64'd0, 64'($urandom_range(0, 3)));
                        end
                        FDIV_S:
                        begin
                            InA = fp_pack(Fmt, s, 64'd0, rand_frac(Fmt));
                            InB = fp_pack(Fmt, sb, 64'(fp_bias(Fmt) + $urandom_range(0, 3)), rand_frac(Fmt));
                            if($urandom_range(0, 1))
                                InA = fp_pack(Fmt, s, 64'd1, rand_frac(Fmt));
                            if($urandom_range(0, 2) == 0)
                            begin
                                InB = fp_pack(Fmt, sb, 64'(fp_bias(Fmt) + $urandom_range(0, 3)), 64'd0);
                                InA = InA & ~64'd7;
                            end
                        end
                        default:
                        begin
                            InA = fp_pack(Fmt, s, 64'd0, rand_frac(Fmt));
                            InB = fp_pack(Fmt, sb, 64'd0, rand_frac(Fmt));
                        end
                    endcase
                end
                default: ;
            endcase
            rebox();
        endfunction:post_randomize

        // Formats the item inputs and outputs as a printable string.
        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0d | valid = %0d | hold = %0d | kind = %s | fmt = %s | InA = %f/%0h | InB = %f/%0h | InC = %f/%0h | IntA = %0h | round = %s | op = %s Outputs: busy = %0d | done = %0d | held = %0d | Result = %f/%0h | IntResult = %0h | Fflags(NV DZ OF UF NX) = %05b",
            rst,valid,hold,kind.name(),Fmt.name(),to_real(a_fmt(),InA),InA,to_real(Fmt,InB),InB,to_real(Fmt,InC),InC,IntA,
            round_mode.name(),operation.name(),
            busy,done,held,to_real(Fmt,Result),Result,IntResult,Fflags);
        endfunction: convert2str

        // Returns a printable summary of the busy and hold status.
        virtual function string getbusystatus();
            return $sformatf("busy=%0d done=%0d", busy, done);
        endfunction: getbusystatus

        // Returns a printable string of the output fields.
        virtual function string getoutputs();
            return $sformatf("Result=%0h IntResult=%0h Fflags=%05b", Result, IntResult, Fflags);
        endfunction: getoutputs

        // Log one field mismatch; returns 1 when the field matches
        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info(get_type_name(), $sformatf("%s mismatch: Expected: %0h Actual: %0h", name, exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // Compares this item (actual) against rhs (expected), checking the result for FPR-destination operations.
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            flp_item other;
            bit ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a flp_item")
                return 1'b0;
            end

            ok = super.do_compare(rhs, comparer);
            ok &= chk("Fflags", 64'(this.Fflags), 64'(other.Fflags));
            if(!rst || !is_int_op(operation))
                ok &= chk("Result", 64'(this.Result), 64'(other.Result));
            if(!rst || is_int_op(operation))
                ok &= chk("IntResult", 64'(this.IntResult), 64'(other.IntResult));
            return ok;
        endfunction:do_compare

        // Copies all fields from another flp_item.
        virtual function void do_copy (uvm_object rhs);
            flp_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a flp_item")
                return;
            end
            super.do_copy(rhs);
            copy_inputs(rhs);
            copy_outputs(rhs);
            this.kind = other.kind;
        endfunction:do_copy

        // Copies only the output fields from another flp_item.
        virtual function void copy_outputs (uvm_object rhs);
            flp_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a flp_item")
                return;
            end
            this.busy = other.busy;
            this.done = other.done;
            this.held = other.held;
            this.Result = other.Result;
            this.IntResult = other.IntResult;
            this.Fflags = other.Fflags;
        endfunction:copy_outputs

        // Copies only the input fields from another flp_item.
        virtual function void copy_inputs (uvm_object rhs);
            flp_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a flp_item")
                return;
            end
            this.rst = other.rst;
            this.valid = other.valid;
            this.hold = other.hold;
            this.InA = other.InA;
            this.InB = other.InB;
            this.InC = other.InC;
            this.IntA = other.IntA;
            this.Fmt = other.Fmt;
            this.round_mode = other.round_mode;
            this.operation = other.operation;
        endfunction:copy_inputs

    endclass: flp_item
endpackage:flp_item_pkg
