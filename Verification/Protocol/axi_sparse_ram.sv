// =============================================================================
// axi_sparse_ram.sv
// -----------------------------------------------------------------------------
// Verification-only AXI4 slave with a sparse byte-addressed memory (associative
// array), so a 32-bit address space needs no allocation. Same ports and timing
// as Design/Models/risc_data_memory.sv: INCR and FIXED bursts, byte strobes,
// OKAY on every response, one transaction per direction at a time. Locations
// never written read 0. A read returns the whole aligned bus word at the
// beat address, whatever the beat size, like risc_data_memory.
//
// Reused by the SoC bench as the DRAM behind the decoder.
// =============================================================================
import shared_pkg::*;

module axi_sparse_ram
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4
)
(
    input  logic                            clk,
    input  logic                            rst,

    // AXI4 slave write address channel
    input  logic       [ADDR_WIDTH-1:0]     MAWAddr,
    input  logic       [7:0]                MAWLen,
    input  logic       [AXI_SIZE-1:0]       MAWSize,
    input  axi_burst_t                      MAWBurst,
    input  logic                            MAWValid,
    output logic                            MAWReady,

    // AXI4 slave write data channel
    input  logic       [DATA_WIDTH-1:0]     MWData,
    input  logic       [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                            MWLast,
    input  logic                            MWValid,
    output logic                            MWReady,

    // AXI4 slave write response channel
    input  logic                            MBReady,
    output axi_resp_t                       MBResp,
    output logic                            MBValid,

    // AXI4 slave read address channel
    input  logic       [ADDR_WIDTH-1:0]     MARAddr,
    input  logic       [7:0]                MARLen,
    input  logic       [AXI_SIZE-1:0]       MARSize,
    input  axi_burst_t                      MARBurst,
    input  logic                            MARValid,
    output logic                            MARReady,

    // AXI4 slave read data channel
    input  logic                            MRReady,
    output logic       [DATA_WIDTH-1:0]     MRRData,
    output axi_resp_t                       MRRResp,
    output logic                            MRRLast,
    output logic                            MRRValid
);

    localparam int BYTES = DATA_WIDTH / 8;

    bit [7:0]              mem [bit [ADDR_WIDTH-1:0]];
    logic [ADDR_WIDTH-1:0] raddr, waddr;
    logic [AXI_SIZE-1:0]   rsize, wsize;
    axi_burst_t            rburst, wburst;
    logic [7:0] rlen, rcnt;
    logic       read_active, write_active;

    function automatic logic [DATA_WIDTH-1:0] read_word (input logic [ADDR_WIDTH-1:0] addr);
        logic [ADDR_WIDTH-1:0] base;
        base = addr & ~ADDR_WIDTH'(BYTES - 1);
        for (int i = 0; i < BYTES; i++)
        begin
            read_word[8*i +: 8] = mem.exists(base + ADDR_WIDTH'(i)) ? mem[base + ADDR_WIDTH'(i)] : 8'h00;
        end
    endfunction:read_word

    function automatic logic [ADDR_WIDTH-1:0] next_addr (input logic [ADDR_WIDTH-1:0] addr,
                                                          input logic [AXI_SIZE-1:0] size, input axi_burst_t burst);
        next_addr = (burst == FIXED) ? addr : addr + (ADDR_WIDTH'(1) << size);
    endfunction:next_addr

    assign MARReady = !read_active;
    assign MAWReady = !write_active && !MBValid;
    assign MWReady  = write_active;
    assign MBResp   = AXI_OKAY;
    assign MRRResp  = AXI_OKAY;

    always @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            read_active  <= 1'b0;
            write_active <= 1'b0;
            MRRValid     <= 1'b0;
            MRRLast      <= 1'b0;
            MRRData      <= '0;
            MBValid      <= 1'b0;
            raddr <= '0;
            waddr <= '0;
            rlen  <= '0;
            rcnt  <= '0;
            rsize <= '0;
            wsize <= '0;
            rburst <= FIXED;
            wburst <= FIXED;
        end
        else
        begin
            if (MARValid && MARReady)
            begin
                read_active <= 1'b1;
                MRRValid    <= 1'b1;
                MRRData     <= read_word(MARAddr);
                MRRLast     <= (MARLen == 8'd0);
                raddr  <= MARAddr;
                rlen   <= MARLen;
                rsize  <= MARSize;
                rburst <= MARBurst;
                rcnt   <= 8'd0;
            end
            else if (MRRValid && MRReady)
            begin
                if (MRRLast)
                begin
                    read_active <= 1'b0;
                    MRRValid    <= 1'b0;
                    MRRLast     <= 1'b0;
                end
                else
                begin
                    rcnt    <= rcnt + 8'd1;
                    raddr   <= next_addr(raddr, rsize, rburst);
                    MRRData <= read_word(next_addr(raddr, rsize, rburst));
                    MRRLast <= ((rcnt + 8'd1) == rlen);
                end
            end

            if (MAWValid && MAWReady)
            begin
                write_active <= 1'b1;
                waddr  <= MAWAddr;
                wsize  <= MAWSize;
                wburst <= MAWBurst;
            end
            else if (MWValid && MWReady)
            begin
                for (int i = 0; i < BYTES; i++)
                begin
                    if (MWStrb[i])
                        mem[(waddr & ~ADDR_WIDTH'(BYTES - 1)) + ADDR_WIDTH'(i)] = MWData[8*i +: 8];
                end
                waddr <= next_addr(waddr, wsize, wburst);
                if (MWLast)
                begin
                    write_active <= 1'b0;
                    MBValid      <= 1'b1;
                end
            end
            if (MBValid && MBReady)
                MBValid <= 1'b0;
        end
    end

    // The burst length is carried by WLAST; AWLEN is checked by AXI_Assertions
    logic unused_len;
    assign unused_len = ^MAWLen;

endmodule
