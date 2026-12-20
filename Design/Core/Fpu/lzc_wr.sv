// Instantiated in flp_fma as SumLzc and in flp_div as InputALZC and InputBLZC.
module lzc_wr #(
    parameter int WIDTH = 24
)(
    input  logic [WIDTH-1:0]       A_in,
    output logic [$clog2(WIDTH)-1:0] leading_zeros, 
    output logic                   is_zero
);

    localparam int PWR2_W = 1 << $clog2(WIDTH);

    
    logic [PWR2_W-1:0]          padded_A;
    logic [$clog2(PWR2_W)-1:0]  tree_count;
    logic                       tree_valid;

    // Zero-pads the input at the least significant end to a power-of-two width.
    always_comb begin
        padded_A = '0;
        padded_A[PWR2_W-1 : PWR2_W-WIDTH] = A_in; 
    end

    lzc #(
        .WIDTH(PWR2_W)
    ) core_tree (
        .A_in  (padded_A),
        .Z_out (tree_count),
        .V_flag(tree_valid)
    );

    // Converts the tree count and valid flag into the leading-zero count and the zero flag.
    always_comb begin
        is_zero = ~tree_valid;
        
        if (is_zero) begin
            leading_zeros = ($clog2(WIDTH))'(WIDTH);
        end else begin
            leading_zeros = tree_count[$clog2(WIDTH)-1:0];
        end
    end

endmodule




// Instantiated in lzc_wr as core_tree and in lzc as left_node and right_node.
module lzc #(
    parameter int WIDTH = 32
)(
    input  logic [WIDTH-1:0]       A_in,
    output logic [$clog2(WIDTH)-1:0] Z_out,
    output logic                   V_flag
);

    localparam int HALF_WIDTH = WIDTH / 2;

    generate
        if (WIDTH == 1) 
        begin : gen_base_1
            // Reports a one-bit input as valid when set with a count of zero.
            always_comb
            begin
                Z_out  = '0;
                V_flag = A_in[0];
            end
        end 
        
        else if (WIDTH == 2) 
        begin : gen_base_2
            // Evaluates the two bits directly: valid when either is set, count one when the upper bit is clear.
            always_comb
            begin
                V_flag = A_in[1] | A_in[0];
                Z_out  = ~A_in[1];
            end
        end 
        
        else 
        begin : gen_tree
            
            logic [$clog2(HALF_WIDTH)-1:0] Z_left;
            logic                          V_left;
            
            logic [$clog2(HALF_WIDTH)-1:0] Z_right;
            logic                          V_right;
            
            lzc #(
                .WIDTH(HALF_WIDTH)
            ) left_node (
                .A_in(A_in[WIDTH-1 : HALF_WIDTH]),
                .Z_out(Z_left),
                .V_flag(V_left)
            );
            
            lzc #(
                .WIDTH(HALF_WIDTH)
            ) right_node (
                .A_in(A_in[HALF_WIDTH-1 : 0]),
                .Z_out(Z_right),
                .V_flag(V_right)
            );
            
            // Marks the result valid when either half holds a set bit.
            always_comb
            begin
                V_flag = V_left | V_right;
            end
            
            // Takes the count from the left half when it holds a set bit, otherwise from the right half with the upper count bit set.
            always_comb 
            begin
                if (V_left) 
                begin
                    Z_out = {1'b0, Z_left};
                end 
                else 
                begin
                    Z_out = {1'b1, Z_right};
                end
            end
        end
    endgenerate

endmodule