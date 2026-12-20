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
    logic            ready_q;
    logic            err_sel;
    localparam bit   WIDE = (shared_pkg::FINAL_DATA_WIDTH == 64);

    assign PRData  = rd_word;
    assign PReady  = ready_q;
    assign PSlvErr = PSel && PEnable && ready_q && err_sel;

    // Selects the offsets for which the model raises PSLVERR.
    always_comb
    begin
        err_sel = (PAddr[4:2] == 3'b111);
        if (WIDE)
            err_sel = err_sel || (PAddr[5:2] == 4'b0100) || (PAddr[5:3] == 3'b101);
    end

    // Models the ready toggle, the registered read data and the strobed write memory.
    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            ready_q <= 1'b1;
            rd_word <= '0;
        end
        else
        begin
            ready_q <= ($urandom_range(0, 3) != 0);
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
