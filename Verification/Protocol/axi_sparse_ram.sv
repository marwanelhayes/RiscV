import shared_pkg::*;

// Instantiated in bus_top as Dram and in soc_top as Dram.
module axi_sparse_ram
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4,
    parameter bit KEYED_ERR  = 1'b0
)
(
    input  logic                  clk,
    input  logic                  rst,

    input  logic [ADDR_WIDTH-1:0] MAWAddr,
    input  logic [7:0]            MAWLen,
    input  logic [AXI_SIZE-1:0]   MAWSize,
    input  axi_burst_t            MAWBurst,
    input  logic                  MAWValid,
    output logic                  MAWReady,

    input  logic [DATA_WIDTH-1:0] MWData,
    input  logic [(DATA_WIDTH/8)-1:0] MWStrb,
    input  logic                  MWLast,
    input  logic                  MWValid,
    output logic                  MWReady,

    input  logic                  MBReady,
    output axi_resp_t             MBResp,
    output logic                  MBValid,

    input  logic [ADDR_WIDTH-1:0] MARAddr,
    input  logic [7:0]            MARLen,
    input  logic [AXI_SIZE-1:0]   MARSize,
    input  axi_burst_t            MARBurst,
    input  logic                  MARValid,
    output logic                  MARReady,

    input  logic                  MRReady,
    output logic [DATA_WIDTH-1:0] MRRData,
    output axi_resp_t             MRRResp,
    output logic                  MRRLast,
    output logic                  MRRValid
);

    localparam int BYTES = DATA_WIDTH / 8;

    bit [7:0]              mem [bit [ADDR_WIDTH-1:0]];
    logic [ADDR_WIDTH-1:0] raddr, waddr;
    logic [AXI_SIZE-1:0]   rsize, wsize;
    axi_burst_t            rburst, wburst;
    logic [7:0]            rlen, rcnt, wlen;
    logic                  read_active, write_active;

    bit [DATA_WIDTH-1:0]   dense [];
    logic [ADDR_WIDTH-1:0] dense_base;

    // Allocates the dense backing store for a window of words at the given base.
    function void alloc_dense (input logic [ADDR_WIDTH-1:0] base, input int words);
        dense_base = base;
        dense      = new[words];
    endfunction:alloc_dense

    // Returns the word index of the aligned bus word inside the dense window, or -1 outside it.
    function automatic int dense_index (input logic [ADDR_WIDTH-1:0] base);
        logic [ADDR_WIDTH-1:0] off;
        off = base - dense_base;
        if (dense.size() != 0 && base >= dense_base && (off / ADDR_WIDTH'(BYTES)) < ADDR_WIDTH'(dense.size()))
            return int'(off / ADDR_WIDTH'(BYTES));
        return -1;
    endfunction:dense_index

    // Returns the stored word at an address from the dense or sparse store.
    function automatic logic [DATA_WIDTH-1:0] read_word (input logic [ADDR_WIDTH-1:0] addr);
        logic [ADDR_WIDTH-1:0] base;
        int                    w;
        base = addr & ~ADDR_WIDTH'(BYTES - 1);
        w = dense_index(base);
        if (w >= 0)
            return dense[w];
        for (int i = 0; i < BYTES; i++)
        begin
            read_word[8*i +: 8] = mem.exists(base + ADDR_WIDTH'(i)) ? mem[base + ADDR_WIDTH'(i)] : 8'h00;
        end
    endfunction:read_word

    // Returns the address of the next beat of a burst; a WRAP burst wraps at the size of the whole burst.
    function automatic logic [ADDR_WIDTH-1:0] next_addr (input logic [ADDR_WIDTH-1:0] addr, input logic [AXI_SIZE-1:0] size,
                                                          input axi_burst_t burst, input logic [7:0] len);
        logic [ADDR_WIDTH-1:0] mask;
        next_addr = addr + (ADDR_WIDTH'(1) << size);
        mask = ((ADDR_WIDTH'(len) + ADDR_WIDTH'(1)) << size) - ADDR_WIDTH'(1);
        if (burst == FIXED)
            next_addr = addr;
        else if (burst == WRAP)
            next_addr = (addr & ~mask) | (next_addr & mask);
    endfunction:next_addr

    assign MARReady = !read_active;
    assign MAWReady = !write_active && !MBValid;
    assign MWReady  = write_active;

    axi_resp_t  werr = AXI_OKAY;

    bit                    err_on;
    logic [ADDR_WIDTH-1:0] err_base, err_last;
    axi_resp_t             err_resp = AXI_SLVERR;

    // Returns the error response of the run-time error window, or the one keyed by bits 11:4 of the address when enabled.
    function automatic axi_resp_t key_resp (input logic [ADDR_WIDTH-1:0] addr);
        key_resp = AXI_OKAY;
        if (err_on && addr >= err_base && addr <= err_last)
            key_resp = err_resp;
        if (KEYED_ERR)
        begin
            if (addr[11:4] == 8'hEE)
                key_resp = AXI_SLVERR;
            else if (addr[11:4] == 8'hDD)
                key_resp = AXI_DECERR;
        end
    endfunction:key_resp

    // Drives the write response and the keyed read response.
    always_comb
    begin
        MBResp  = werr;
        MRRResp = key_resp(raddr);
    end

    // Runs the read and write burst state machines with reset.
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
            wlen  <= '0;
            rburst <= FIXED;
            wburst <= FIXED;
            werr   <= AXI_OKAY;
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
                    raddr   <= next_addr(raddr, rsize, rburst, rlen);
                    MRRData <= read_word(next_addr(raddr, rsize, rburst, rlen));
                    MRRLast <= ((rcnt + 8'd1) == rlen);
                end
            end

            if (MAWValid && MAWReady)
            begin
                write_active <= 1'b1;
                werr   <= AXI_OKAY;
                waddr  <= MAWAddr;
                wsize  <= MAWSize;
                wburst <= MAWBurst;
                wlen   <= MAWLen;
            end
            else if (MWValid && MWReady)
            begin
                for (int i = 0; i < BYTES; i++)
                begin
                    if (MWStrb[i] && key_resp(waddr) == AXI_OKAY)
                    begin
                        if (dense_index(waddr & ~ADDR_WIDTH'(BYTES - 1)) >= 0)
                            dense[dense_index(waddr & ~ADDR_WIDTH'(BYTES - 1))][8*i +: 8] = MWData[8*i +: 8];
                        else
                            mem[(waddr & ~ADDR_WIDTH'(BYTES - 1)) + ADDR_WIDTH'(i)] = MWData[8*i +: 8];
                    end
                end
                if (key_resp(waddr) == AXI_DECERR || (key_resp(waddr) == AXI_SLVERR && werr == AXI_OKAY))
                    werr <= key_resp(waddr);
                waddr <= next_addr(waddr, wsize, wburst, wlen);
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

endmodule
