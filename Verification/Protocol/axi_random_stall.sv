import shared_pkg::*;

// Instantiated in bus_top, mem_top, risc_top, soc_top and fetch_top between an AXI Manager and its memory or bridge.
module axi_random_stall
#(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int AXI_SIZE   = 4
)
(
    input  logic clk,

    input  logic [ADDR_WIDTH-1:0]     m_MAWAddr,
    input  logic [7:0]                m_MAWLen,
    input  logic [AXI_SIZE-1:0]       m_MAWSize,
    input  axi_burst_t                m_MAWBurst,
    input  logic                      m_MAWValid,
    output logic                      m_MAWReady,
    input  logic [DATA_WIDTH-1:0]     m_MWData,
    input  logic [(DATA_WIDTH/8)-1:0] m_MWStrb,
    input  logic                      m_MWLast,
    input  logic                      m_MWValid,
    output logic                      m_MWReady,
    input  logic                      m_MBReady,
    output axi_resp_t                 m_MBResp,
    output logic                      m_MBValid,
    input  logic [ADDR_WIDTH-1:0]     m_MARAddr,
    input  logic [7:0]                m_MARLen,
    input  logic [AXI_SIZE-1:0]       m_MARSize,
    input  axi_burst_t                m_MARBurst,
    input  logic                      m_MARValid,
    output logic                      m_MARReady,
    input  logic                      m_MRReady,
    output logic [DATA_WIDTH-1:0]     m_MRRData,
    output axi_resp_t                 m_MRRResp,
    output logic                      m_MRRLast,
    output logic                      m_MRRValid,

    output logic [ADDR_WIDTH-1:0]     s_MAWAddr,
    output logic [7:0]                s_MAWLen,
    output logic [AXI_SIZE-1:0]       s_MAWSize,
    output axi_burst_t                s_MAWBurst,
    output logic                      s_MAWValid,
    input  logic                      s_MAWReady,
    output logic [DATA_WIDTH-1:0]     s_MWData,
    output logic [(DATA_WIDTH/8)-1:0] s_MWStrb,
    output logic                      s_MWLast,
    output logic                      s_MWValid,
    input  logic                      s_MWReady,
    output logic                      s_MBReady,
    input  axi_resp_t                 s_MBResp,
    input  logic                      s_MBValid,
    output logic [ADDR_WIDTH-1:0]     s_MARAddr,
    output logic [7:0]                s_MARLen,
    output logic [AXI_SIZE-1:0]       s_MARSize,
    output axi_burst_t                s_MARBurst,
    output logic                      s_MARValid,
    input  logic                      s_MARReady,
    output logic                      s_MRReady,
    input  logic [DATA_WIDTH-1:0]     s_MRRData,
    input  axi_resp_t                 s_MRRResp,
    input  logic                      s_MRRLast,
    input  logic                      s_MRRValid
);

    int unsigned stall_pct = 0;
    int unsigned bresp_err_pct = 0;
    logic        open_aw = 1, open_w = 1, open_b = 1, open_ar = 1, open_r = 1;
    logic        b_err = 0;

    // Reads the stall and bresp error percentages from the command line.
    initial
    begin
        void'($value$plusargs("AXI_STALL_PCT=%d", stall_pct));
        if(stall_pct > 95)
            stall_pct = 95;
        void'($value$plusargs("AXI_BRESP_ERR_PCT=%d", bresp_err_pct));
    end

    // Keeps each channel gate open once VALID is visible, until READY accepts the beat.
    always @(posedge clk)
    begin
        open_aw <= (s_MAWValid && !s_MAWReady) || ($urandom_range(0, 99) >= stall_pct);
        open_w  <= (s_MWValid && !s_MWReady) || ($urandom_range(0, 99) >= stall_pct);
        open_b  <= (m_MBValid && !m_MBReady) || ($urandom_range(0, 99) >= stall_pct);
        open_ar <= (s_MARValid && !s_MARReady) || ($urandom_range(0, 99) >= stall_pct);
        open_r  <= (m_MRRValid && !m_MRReady) || ($urandom_range(0, 99) >= stall_pct);
        if(bresp_err_pct != 0 && !(m_MBValid && !m_MBReady))
            b_err <= ($urandom_range(0, 99) < bresp_err_pct);
    end

    // Gates the VALID and READY of each channel with the stall state.
    always_comb
    begin
        s_MAWAddr  = m_MAWAddr;
        s_MAWLen   = m_MAWLen;
        s_MAWSize  = m_MAWSize;
        s_MAWBurst = m_MAWBurst;
        s_MAWValid = m_MAWValid & open_aw;
        m_MAWReady = s_MAWReady & open_aw;
        s_MWData   = m_MWData;
        s_MWStrb   = m_MWStrb;
        s_MWLast   = m_MWLast;
        s_MWValid  = m_MWValid & open_w;
        m_MWReady  = s_MWReady & open_w;
        m_MBResp   = b_err ? AXI_SLVERR : s_MBResp;
        m_MBValid  = s_MBValid & open_b;
        s_MBReady  = m_MBReady & open_b;
        s_MARAddr  = m_MARAddr;
        s_MARLen   = m_MARLen;
        s_MARSize  = m_MARSize;
        s_MARBurst = m_MARBurst;
        s_MARValid = m_MARValid & open_ar;
        m_MARReady = s_MARReady & open_ar;
        m_MRRData  = s_MRRData;
        m_MRRResp  = s_MRRResp;
        m_MRRLast  = s_MRRLast;
        m_MRRValid = s_MRRValid & open_r;
        s_MRReady  = m_MRReady & open_r;
    end

endmodule
