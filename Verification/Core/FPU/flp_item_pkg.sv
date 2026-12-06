// =============================================================================
// flp_item_pkg.sv
// -----------------------------------------------------------------------------
// FPU sequence item: operands (rs1, rs2, rs3 FPR values and the GPR rs1), the
// rounding mode and the operation in; Result (FPR result), IntResult (GPR
// result) and Fflags (Unpriv F, accrued exception flags) out.
//
// Results are compared bit-exactly: IEEE 754 / RISC-V F results are correctly
// rounded, so any tolerance would hide real rounding errors. Result is defined
// only for operations with an FPR destination and IntResult only for those
// with a GPR destination (flp_ref_pkg::is_int_op); Fflags is always defined.
//
// `kind` picks the stimulus class (post_randomize fills the operands):
//   K_RANDOM      uniform operands (the sequence adds IEEE corner values)
//   K_SPECIAL     every operand from {+-0, +-inf, qNaN, sNaN, subnormal, normal, extremes}
//   K_FMA_SIGN    one of the four FMA sign variants with special / cancelling operands
//   K_FCVT_BOUND  float -> integer inputs at +-2^31, +-2^63, 2^32, 2^64 (and their
//                 neighbours); integer -> float inputs at the 32/64-bit edges
//   K_TININESS    results near 2^-126 where tininess after rounding (Unpriv 20.5)
//                 decides UF
// =============================================================================
package flp_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import flp_ref_pkg::*;

    typedef enum int {K_RANDOM, K_SPECIAL, K_FMA_SIGN, K_FCVT_BOUND, K_TININESS} flp_kind_t;

    // =========================================================================
    // flp_item: one FPU operation and its observed outputs
    // =========================================================================
    class flp_item extends uvm_sequence_item;

        `uvm_object_utils(flp_item)

        function new (string name = "flp_item");
            super.new(name);
        endfunction: new

        rand logic                            rst;
        rand logic                            valid;
        rand logic                            hold;
        rand logic [FINAL_FLP_WIDTH-1:0]      InA;
        rand logic [FINAL_FLP_WIDTH-1:0]      InB;
        rand logic [FINAL_FLP_WIDTH-1:0]      InC;
        rand logic [FINAL_DATA_WIDTH-1:0]     IntA;
        rand round_mode_t                     round_mode;
        rand fpu_operation_t                  operation;
        rand flp_kind_t                       kind;

        logic                                 accept;   // the unit took the request (sampled, not driven)
        int                                   held;     // cycles done was held before the result was taken
        logic                                 busy;
        logic                                 done;
        logic [FINAL_FLP_WIDTH-1:0]           Result;
        logic [FINAL_DATA_WIDTH-1:0]          IntResult;
        fflags_t                              Fflags;

        constraint LowResetProb { rst   dist {0:=5,1:=1000}; }
        constraint ValidInputs  { valid dist {0:=5,1:=1000}; }
        // The consumer stalls on ~30% of the cycles, so a finished result is held for 0, 1, 2... cycles
        constraint HoldProb     { hold  dist {0:=70,1:=30}; }
        constraint KindProb     { kind dist {K_RANDOM:=40, K_SPECIAL:=20, K_FMA_SIGN:=15, K_FCVT_BOUND:=15, K_TININESS:=10}; }
        // FCVT.L/LU.S and FCVT.S.L/LU exist only for XLEN = 64 (Unpriv 20.7)
        constraint Rv64Only     { FINAL_DATA_WIDTH == 64 || !(operation inside {FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU}); }
        constraint FmaKind      { (kind == K_FMA_SIGN) -> operation inside {FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}; }
        constraint FcvtKind     { (kind == K_FCVT_BOUND) -> operation inside {FCVT_W_S, FCVT_WU_S, FCVT_L_S, FCVT_LU_S,
                                                                              FCVT_S_W, FCVT_S_WU, FCVT_S_L, FCVT_S_LU}; }
        constraint TinyKind     { (kind == K_TININESS) -> operation inside {FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S,
                                                                            FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S}; }

        // One value from the IEEE special classes (Unpriv 20.3, 20.6)
        static function logic [FINAL_FLP_WIDTH-1:0] special_value();
            logic s;
            s = 1'($urandom_range(0, 1));
            case($urandom_range(0, 9))
                0: return {s, 31'h0};                                       // +-0
                1: return {s, 8'hFF, 23'h0};                                // +-inf
                2: return {s, 8'hFF, 1'b1, 22'($urandom)};                  // qNaN
                3: return {s, 8'hFF, 1'b0, 22'($urandom | 1)};              // sNaN
                4: return {s, 8'h00, 23'($urandom | 1)};                    // subnormal
                5: return {s, 8'hFE, 23'h7FFFFF};                           // largest finite
                6: return {s, 8'h01, 23'h0};                                // smallest normal
                7: return {s, 8'd127, 23'h0};                               // +-1
                default: return {s, 8'($urandom_range(110, 140)), 23'($urandom)};
            endcase
        endfunction:special_value

        // Float values at the integer-conversion limits: exact power of two, one ulp either side
        static function logic [FINAL_FLP_WIDTH-1:0] fcvt_bound_value();
            logic [31:0] p;
            logic        s;
            case($urandom_range(0, 5))
                0: p = 32'h4F000000;    // 2^31
                1: p = 32'h4F800000;    // 2^32
                2: p = 32'h5F000000;    // 2^63
                3: p = 32'h5F800000;    // 2^64
                4: p = 32'h3F000000;    // 0.5: ties
                default: p = 32'h3FC00000 + 32'($urandom_range(0, 3)) * 32'h00400000;   // 1.5, 2.5 ...
            endcase
            s = 1'($urandom_range(0, 1));
            if($urandom_range(0, 2) == 0)
                p = p + 32'($urandom_range(0, 2)) - 32'd1;                 // neighbours
            return {s, p[30:0]};
        endfunction:fcvt_bound_value

        // Integers at the 32/64-bit edges
        static function logic [63:0] int_bound_value();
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

        function void post_randomize();
            int unsigned k;
            logic        s;
            logic        sb;
            case(kind)
                K_SPECIAL:
                begin
                    InA = special_value();
                    InB = special_value();
                    InC = special_value();
                end
                K_FMA_SIGN:
                begin
                    InA = special_value();
                    InB = special_value();
                    InC = special_value();
                    if($urandom_range(0, 99) < 25)
                    begin
                        // x*1 +- x: exact cancellation or doubling
                        InB = 32'h3F800000;
                        InC = InA ^ {1'($urandom_range(0, 1)), 31'h0};
                    end
                end
                K_FCVT_BOUND:
                begin
                    InA  = fcvt_bound_value();
                    IntA = FINAL_DATA_WIDTH'(int_bound_value());
                end
                K_TININESS:
                begin
                    k  = $urandom_range(0, 50);
                    s  = 1'($urandom_range(0, 1));
                    sb = 1'($urandom_range(0, 1));
                    case(operation)
                        FMUL_S, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S:
                        begin
                            // (1 + (k+1)2^-23) * 2^-126 (1 - (k+1)2^-23): below 2^-126 by ~2^-46,
                            // tiny before rounding but not after
                            InA = {s, 8'd127, 23'(k + 1)};
                            InB = {s ^ sb, 8'h00, 23'h7FFFFF - 23'(k)};
                            InC = {1'($urandom_range(0, 1)), 8'h00, 23'($urandom_range(0, 3))};
                        end
                        FDIV_S:
                        begin
                            InA = {s, 8'h00, 23'($urandom)};
                            InB = {sb, 8'd127 + 8'($urandom_range(0, 3)), 23'($urandom)};
                            if($urandom_range(0, 1))
                                InA = {s, 8'h01, 23'($urandom)};
                        end
                        default:
                        begin
                            InA = {s, 8'h00, 23'($urandom)};
                            InB = {sb, 8'h00, 23'($urandom)};
                        end
                    endcase
                end
                default: ;
            endcase
        endfunction:post_randomize

        virtual function string convert2str();
            return $sformatf("Inputs: rst = %0d | valid = %0d | hold = %0d | kind = %s | InA = %f/%0h | InB = %f/%0h | InC = %f/%0h | IntA = %0h | round = %s | op = %s Outputs: busy = %0d | done = %0d | held = %0d | Result = %f/%0h | IntResult = %0h | Fflags(NV DZ OF UF NX) = %05b",
            rst,valid,hold,kind.name(),$bitstoshortreal(InA),InA,$bitstoshortreal(InB),InB,$bitstoshortreal(InC),InC,IntA,
            round_mode.name(),operation.name(),
            busy,done,held,$bitstoshortreal(Result),Result,IntResult,Fflags);
        endfunction: convert2str

        virtual function string getbusystatus();
            return $sformatf("busy=%0d done=%0d", busy, done);
        endfunction: getbusystatus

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

        // this = actual, rhs = expected. Result is compared for FPR-destination ops and
        // IntResult for GPR-destination ops; Fflags always. A reset item compares all outputs.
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
            this.round_mode = other.round_mode;
            this.operation = other.operation;
        endfunction:copy_inputs

    endclass: flp_item
endpackage:flp_item_pkg
