// Instantiated in bus_top as FinisherModel, ClintModel, PlicModel and UartModel.
module bus_apb_model
#(
    parameter int OFF_W = 12
)
(
    input  logic             clk,
    input  logic             rst,
    input  logic             PSel,
    input  logic             PEnable,
    input  logic             PWrite,
    input  logic [OFF_W-1:0] PAddr,
    input  logic [31:0]      PWData,
    input  logic [3:0]       PStrb,
    output logic [31:0]      PRData,
    output logic             PReady,
    output logic             PSlvErr
);

    bit [31:0]       mem [bit [OFF_W-3:0]];
    logic [31:0]     rd_word;
    logic [31:0]     noise;
    logic            ready_q;
    logic            err_sel;
    int unsigned     wait_left;
    localparam bit   WIDE = (shared_pkg::FINAL_DATA_WIDTH == 64);
    localparam logic [OFF_W-1:0] SLOW_OFF  = OFF_W'('h40);
    localparam int unsigned      SLOW_WAIT = 8;

    assign PRData  = (PSel && PEnable && ready_q) ? rd_word : noise;
    assign PReady  = ready_q;
    assign PSlvErr = (PSel && PEnable && ready_q) ? err_sel : noise[0];

    // Selects the offsets for which the model raises PSLVERR.
    always_comb
    begin
        err_sel = (PAddr[4:2] == 3'b111);
        if (WIDE)
            err_sel = err_sel || (PAddr[5:2] == 4'b0100) || (PAddr[5:3] == 3'b101);
    end

    // Models the ready toggle, the registered read data, the noise outside a completing cycle and the strobed write memory.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ready_q <= 1'b1;
            rd_word <= '0;
            wait_left <= 0;
            noise <= '1;
        end
        else
        begin
            noise <= $urandom;
            ready_q <= ($urandom_range(0, 3) != 0);
            if (PSel && !PEnable && PAddr == SLOW_OFF)
            begin
                wait_left <= SLOW_WAIT;
                ready_q <= 1'b0;
            end
            else if (wait_left != 0)
            begin
                wait_left <= wait_left - 1;
                ready_q <= 1'b0;
            end
            if (PSel && !PEnable)
                rd_word <= mem.exists(PAddr[OFF_W-1:2]) ? mem[PAddr[OFF_W-1:2]] : 32'h0;
            if (PSel && PEnable && ready_q && PWrite)
            begin
                for (int i = 0; i < 4; i++)
                begin
                    if (PStrb[i])
                        mem[PAddr[OFF_W-1:2]][8*i +: 8] = PWData[8*i +: 8];
                end
            end
        end
    end

endmodule
