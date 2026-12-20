import shared_pkg::*;

// Instantiated in risc_alu as mul.
module wallace_tree #(
    parameter int WIDTH = 32
) (
    input   logic signed [WIDTH-1:0]            A,
    input   logic signed [WIDTH-1:0]            B,
    input   mul_sel_t                           sel,
    output  logic signed [2*WIDTH-1:0]          P
);
    logic [2*WIDTH-1:0] ops     [WIDTH];
    logic [2*WIDTH-1:0] next_ops[WIDTH];
    logic [2*WIDTH-1:0] product;
    logic [WIDTH-1:0]     multiplicand, multiplier;
    logic [1:0] remainder;
    logic MulSign;
    int n , level , out_idx;

    // Returns the bitwise sum output of a 3:2 carry-save compressor.
    function logic [2*WIDTH-1:0] csa_sum (
        input logic [2*WIDTH-1:0] x,
        input logic [2*WIDTH-1:0] y,
        input logic [2*WIDTH-1:0] z
    );
        csa_sum = x ^ y ^ z;
    endfunction

    // Returns the carry output of a 3:2 carry-save compressor, shifted left by one bit.
    function logic [2*WIDTH-1:0] csa_carry (
        input logic [2*WIDTH-1:0] x,
        input logic [2*WIDTH-1:0] y,
        input logic [2*WIDTH-1:0] z
    );
        csa_carry = ((x & y) | (x & z) | (y & z)) << 1;
    endfunction


    // Forms the partial products from the operand magnitudes, reduces them with carry-save levels and applies the product sign.
    always_comb 
    begin
        MulSign = A[WIDTH-1] ^ B[WIDTH-1];
        multiplicand = '0;
        multiplier   = '0;

        // Selects the operand magnitudes by the multiply signedness.
        case(sel)
            unsign: 
            begin
                multiplicand = A;
                multiplier   = B;
            end
            sign: 
            begin
                if(A[WIDTH-1])
                    multiplicand = -A;
                else
                    multiplicand = A;
                if(B[WIDTH-1])
                    multiplier   = -B;
                else
                    multiplier   = B;
            end
            signXunsign: 
            begin
                if(A[WIDTH-1])
                    multiplicand = -A;
                else
                    multiplicand = A;
                multiplier   = B;
            end
            error:
            begin
                multiplicand = '0;
                multiplier   = '0;
            end
        endcase
        
        foreach(ops[j]) 
        begin: gen_pp
            if (multiplier[j])
            begin
                ops[j] = {{WIDTH{1'b0}}, multiplicand} << j;
            end
            else
            begin
                ops[j] = '0;
            end
        end:gen_pp

        n = WIDTH;
  
        for (level = 0; ((level < WIDTH) && (n > 2)); level++) 
        begin: wallace_level

            out_idx = 0;

            for (int i = 0; ((i + 2) < n); i = i+3) 
            begin: compression
                next_ops[out_idx + 0] = csa_sum  (ops[i], ops[i+1], ops[i+2]);
                next_ops[out_idx + 1] = csa_carry(ops[i], ops[i+1], ops[i+2]);
                out_idx += 2;
            end: compression

            remainder = 2'(n % 3);

            if(remainder == 1) 
            begin: leftovers
                next_ops[out_idx] = ops[n-1];
                out_idx += 1;
            end: leftovers
            else if(remainder == 2) 
            begin: leftovers2
                next_ops[out_idx + 0] = ops[n-2];
                next_ops[out_idx + 1] = ops[n-1];
                out_idx += 2;
            end: leftovers2

            for (int k = 0; k < out_idx; k++)
            begin: copy 
                ops[k] = next_ops[k];
            end: copy
            n = out_idx;
        end: wallace_level

        if (n == 0) 
        begin
            product = '0;
        end
        else if (n == 1) 
        begin
            product = ops[0];
        end 
        else 
        begin
            product = ops[0] + ops[1];
        end

        if ((sel == sign)) 
        begin
            if(MulSign) 
                P = -product;
            else 
                P = product;
        end 
        else if ((sel == signXunsign)) 
        begin
            if(A[WIDTH-1]) 
                P = -product;
            else 
                P = product;
        end 
        else
        begin
            P = product;
        end
    end
endmodule
