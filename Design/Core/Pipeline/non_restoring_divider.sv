// Instantiated in execute_stage as DIVIDER.
module non_restoring_divider
#(
    parameter int WIDTH = 32
)
(
    input  logic clk,
    input  logic rst,

    input  logic start,
    input  logic hold,
    output logic done,

    input  logic sign,
    input  logic [WIDTH-1:0] dividend,
    input  logic [WIDTH-1:0] divisor,

    output logic [WIDTH-1:0] quotient,
    output logic [WIDTH-1:0] remainder
);

    localparam int STEPS = WIDTH / 2;
    localparam int COUNT_W = $clog2(STEPS+1);

    logic signed [WIDTH:0] A;
    logic [WIDTH-1:0] Q;
    logic [WIDTH-1:0] M;
    logic [COUNT_W-1:0] Count;
    logic busy;
    logic NegQ, NegR;

    logic signed [WIDTH:0] ANext;
    logic [WIDTH-1:0] R;
    logic [WIDTH-1:0] QNext;

    // Performs two non-restoring division steps per cycle.
    always_comb
    begin
        ANext = A;
        QNext = Q;
        for(int i = 0; i < 2; i++)
        begin
            if(ANext[WIDTH])
                ANext = {ANext[WIDTH-1:0], QNext[WIDTH-1]} + {1'b0, M};
            else
                ANext = {ANext[WIDTH-1:0], QNext[WIDTH-1]} - {1'b0, M};
            QNext = {QNext[WIDTH-2:0], ~ANext[WIDTH]};
        end
    end

    // Registers the divider remainder, quotient, divisor, iteration count, busy and done flags.
    always_ff @(posedge clk or negedge rst)
    begin
        if(!rst)
        begin
            A <= '0;
            Q <= '0;
            M <= '0;
            Count <= '0;
            busy <= 1'b0;
            done <= 1'b0;
            NegQ <= 1'b0;
            NegR <= 1'b0;
        end
        else if(busy)
        begin
            A <= ANext;
            Q <= QNext;
            Count <= Count - 1'b1;
            if(Count == 1)
            begin
                busy <= 1'b0;
                done <= 1'b1;
            end
        end
        else if(done)
        begin
            if(!hold)
                done <= 1'b0;
        end
        else if(start)
        begin
            A <= '0;
            if(sign && dividend[WIDTH-1])
                Q <= -dividend;
            else
                Q <= dividend;
            if(sign && divisor[WIDTH-1])
                M <= -divisor;
            else
                M <= divisor;
            NegQ <= sign && (dividend[WIDTH-1] ^ divisor[WIDTH-1]) && (divisor != '0);
            NegR <= sign && dividend[WIDTH-1];
            Count <= COUNT_W'(STEPS);
            busy <= 1'b1;
        end
    end

    // Corrects the final remainder and applies the signs to the quotient and remainder.
    always_comb
    begin
        if(A[WIDTH])
            R = WIDTH'(A + {1'b0, M});
        else
            R = WIDTH'(A);
        if(NegQ)
            quotient = -Q;
        else
            quotient = Q;
        if(NegR)
            remainder = -R;
        else
            remainder = R;
    end

endmodule
