// =============================================================================
// bus_apb_model.sv
// -----------------------------------------------------------------------------
// Verification-only APB4 slave: a sparse word register file (unwritten words
// read 0, byte strobes honoured) standing in for one SoC device behind the
// bridge. PSLVERR is always 0. PREADY is high in 3 of 4 access cycles at random,
// so the bridge sees wait states (APB access phase extended until PREADY).
//
// The device takes the low OFF_W bits of the shared PADDR bus.
// =============================================================================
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
    logic [31:0]     rd_word;               // word at PAddr, captured in the setup phase
    logic            ready_q;

    assign PRData  = rd_word;
    assign PReady  = ready_q;
    assign PSlvErr = 1'b0;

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
