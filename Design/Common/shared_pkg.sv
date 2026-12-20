`ifndef XLEN
    `define XLEN 32
`endif

// Used by every Design unit that imports shared_pkg and by the Verification packages and tops.
package shared_pkg;
    typedef enum logic [6:0] 
    { 
        R_TYPE       = 7'b011_0011 , 
        LOAD         = 7'b000_0011 , 
        S_TYPE       = 7'b010_0011 , 
        B_TYPE       = 7'b110_0011 , 
        I_TYPE       = 7'b001_0011 , 
        JAL          = 7'b110_1111 , 
        JALR         = 7'b110_0111 , 
        LUI          = 7'b011_0111 ,
        AUIPC        = 7'b001_0111 ,
        MISC_MEM     = 7'b000_1111 ,
        OP_IMM_32    = 7'b001_1011 ,
        OP_32        = 7'b011_1011 ,
        AMO          = 7'b010_1111 ,
        CSR          = 7'b111_0011 ,
        FLOATING_PT  = 7'b101_0011 ,
        LOAD_FP      = 7'b000_0111 ,
        STORE_FP     = 7'b010_0111 ,
        FMADD        = 7'b100_0011 ,
        FMSUB        = 7'b100_0111 ,
        FNMSUB       = 7'b100_1011 ,
        FNMADD       = 7'b100_1111
    } opcode_t;

    typedef enum logic [4:0] 
    { 
        ADD     = 0     , 
        SUB     = 1     , 
        AND     = 2     , 
        OR      = 3     , 
        XOR     = 4     , 
        SLT     = 5     , 
        SLTU    = 6     , 
        SLL     = 7     , 
        SRL     = 8     , 
        SRA     = 9     ,
        MUL     = 10    ,
        MULH    = 11    ,
        MULHSU  = 12    ,
        MULHU   = 13    ,
        DIV     = 14    ,
        DIVU    = 15    ,
        REM     = 16    ,
        REMU    = 17    
    } alu_operation_t;

    typedef enum logic [1:0] 
    { 
        unsign      = 2'b00 , 
        sign        = 2'b01 , 
        signXunsign = 2'b10 ,
        error       = 2'b11
    } mul_sel_t;

    typedef enum logic [4:0] 
    { 
        zero, 
        ra, 
        sp, 
        gp, 
        tp, 
        t0, 
        t1, 
        t2, 
        s0_fp, 
        s1, 
        a0, 
        a1, 
        a2, 
        a3, 
        a4, 
        a5, 
        a6, 
        a7, 
        s2, 
        s3, 
        s4, 
        s5, 
        s6, 
        s7, 
        s8, 
        s9, 
        s10, 
        s11, 
        t3, 
        t4, 
        t5, 
        t6
    } gpr_t;

    typedef enum logic [2:0] 
    { 
        BEQ     = 3'b000 , 
        BNE     = 3'b001 , 
        BLT     = 3'b100 , 
        BGE     = 3'b101 , 
        BLTU    = 3'b110 , 
        BGEU    = 3'b111
    } branch_t;

    typedef enum logic [2:0] 
    { 
        csrrw   = 3'b001 , 
        csrrs   = 3'b010 , 
        csrrc   = 3'b011 , 
        csrrwi  = 3'b101 , 
        csrrsi  = 3'b110 , 
        csrrci  = 3'b111 , 
        system  = 3'b000
    } csr_t;

    typedef enum logic [11:0] 
    { 
        fflags      = 12'h001 ,
        frm         = 12'h002 ,
        fcsr        = 12'h003 ,
        sstatus     = 12'h100 ,
        sie         = 12'h104 ,
        stvec       = 12'h105 ,
        scounteren  = 12'h106 ,
        senvcfg     = 12'h10A ,
        stimecmp    = 12'h14D ,
        stimecmph   = 12'h15D ,
        sscratch    = 12'h140 ,
        sepc        = 12'h141 ,
        scause      = 12'h142 ,
        stval       = 12'h143 ,
        sip         = 12'h144 ,
        satp        = 12'h180 ,
        mstatus     = 12'h300 ,
        misa        = 12'h301 ,
        medeleg     = 12'h302 ,
        mideleg     = 12'h303 ,
        mie         = 12'h304 ,
        mtvec       = 12'h305 ,
        mcounteren  = 12'h306 ,
        menvcfg     = 12'h30A ,
        menvcfgh    = 12'h31A ,
        mscratch    = 12'h340 ,
        mepc        = 12'h341 ,
        mcause      = 12'h342 ,
        mtval       = 12'h343 ,
        mip         = 12'h344 , 
        mstatush    = 12'h310 ,
        medelegh    = 12'h312 ,
        pmpcfg0     = 12'h3A0 ,
        pmpaddr0    = 12'h3B0 ,
        mcycle      = 12'hB00 ,
        minstret    = 12'hB02 ,
        mcycleh     = 12'hB80 ,
        minstreth   = 12'hB82 ,
        cycle       = 12'hC00 ,
        time_csr    = 12'hC01 ,
        instret     = 12'hC02 ,
        cycleh      = 12'hC80 ,
        timeh_csr   = 12'hC81 ,
        instreth    = 12'hC82 ,
        tselect     = 12'h7A0 ,
        tdata1      = 12'h7A1 ,
        tdata2      = 12'h7A2 ,
        tdata3      = 12'h7A3 ,
        tinfo       = 12'h7A4 ,
        mvendorid   = 12'hF11 ,
        marchid     = 12'hF12 ,
        mimpid      = 12'hF13 ,
        mhartid     = 12'hF14
    } csr_index_t;

    typedef enum logic [1:0]
    {
        UserMode        = 2'b00 ,
        SupervisorMode  = 2'b01 ,
        MachineMode     = 2'b11
    } priv_mode_t;

    typedef enum logic [2:0] 
    { 
        B   = 3'b000 , 
        HW  = 3'b001 , 
        W   = 3'b010 , 
        D   = 3'b011 ,
        BU  = 3'b100 , 
        HWU = 3'b101 ,
        WU  = 3'b110
    } load_store_t;

    typedef enum logic [4:0]
    {
        AMO_ADD     = 5'b00000 ,
        AMO_SWAP    = 5'b00001 ,
        AMO_LR      = 5'b00010 ,
        AMO_SC      = 5'b00011 ,
        AMO_XOR     = 5'b00100 ,
        AMO_OR      = 5'b01000 ,
        AMO_AND     = 5'b01100 ,
        AMO_MIN     = 5'b10000 ,
        AMO_MAX     = 5'b10100 ,
        AMO_MINU    = 5'b11000 ,
        AMO_MAXU    = 5'b11100
    } amo_op_t;

    typedef enum logic [1:0]
    {
        ALUToReg    = 2'b00 ,
        MemToReg    = 2'b01 ,   
        PCToReg     = 2'b10 ,
        CSRToReg    = 2'b11
    } selector_t;

    typedef enum logic [4:0]
    {
        InstrAddrMisaligned = 5'd0,
        InstrAccessFault    = 5'd1,
        IllegalInstr        = 5'd2,
        Breakpoint          = 5'd3,
        LoadAddrMisaligned  = 5'd4,
        LoadAccessFault     = 5'd5,
        StoreAddrMisaligned = 5'd6,
        StoreAccessFault    = 5'd7,
        EcallU              = 5'd8,
        EcallS              = 5'd9,
        EcallM              = 5'd11,
        InstrPageFault      = 5'd12,
        LoadPageFault       = 5'd13,
        StorePageFault      = 5'd15
    } exc_cause_t;

    typedef enum bit 
    {
        SINGLE = 1'b0,
        DOUBLE = 1'b1
    } flp_t;

    typedef enum logic [2:0] 
    {
        RNE     = 3'b000,
        RTZ     = 3'b001,
        RDN     = 3'b010,
        RUP     = 3'b011,
        RMM     = 3'b100,
        DYN     = 3'b111
    } round_mode_t;

    typedef struct packed
    {
        logic NV;
        logic DZ;
        logic OF;
        logic UF;
        logic NX;
    } fflags_t;

    typedef enum logic [1:0]
    {
        MisLo,
        MisHi,
        MisLoWr
    } mis_state_t;

    typedef enum logic [4:0]
    {
        f0,
        f1,
        f2,
        f3,
        f4,
        f5,
        f6,
        f7,
        f8,
        f9,
        f10,
        f11,
        f12,
        f13,
        f14,
        f15,
        f16,
        f17,
        f18,
        f19,
        f20,
        f21,
        f22,
        f23,
        f24,
        f25,
        f26,
        f27,
        f28,
        f29,
        f30,
        f31
    } fpr_t;

    typedef enum logic [4:0] 
    { 
        FADD_S      = 0     , 
        FSUB_S      = 1     , 
        FMUL_S      = 2     , 
        FDIV_S      = 3     , 
        FSQRT_S     = 4     ,
        FSGNJ_S     = 5     ,
        FSGNJN_S    = 6     ,
        FSGNJX_S    = 7     ,
        FMIN_S      = 8     ,
        FMAX_S      = 9     ,
        FCVT_W_S    = 10    ,
        FCVT_WU_S   = 11    ,
        FMV_X_S     = 12    ,
        FEQ_S       = 13    ,
        FLT_S       = 14    ,
        FLE_S       = 15    ,
        FCLASS_S    = 16    ,
        FCVT_S_W    = 17    ,
        FCVT_S_WU   = 18    ,
        FMV_S_X     = 19    ,
        NOOPERATION = 20    ,
        FMADD_S     = 21    ,
        FMSUB_S     = 22    ,
        FNMSUB_S    = 23    ,
        FNMADD_S    = 24    ,
        FCVT_L_S    = 25    ,
        FCVT_LU_S   = 26    ,
        FCVT_S_L    = 27    ,
        FCVT_S_LU   = 28    ,
        FCVT_S_D    = 29    ,
        FCVT_D_S    = 30
    } fpu_operation_t;

    typedef enum logic [1:0]
    {
        FPUToReg = 2'b00,
        RegToFPU = 2'b01,
        FPUToFPU = 2'b10
    } move_operation_t;

    typedef enum logic [2:0]
    {
        INIT_DIV  = 3'b000,
        IDLE_DIV  = 3'b001,
        SPLIT_DIV = 3'b010,
        DIV_DIV   = 3'b011,
        ROUND_DIV = 3'b100,
        DONE_DIV  = 3'b101
    } flp_div_state_t;

    typedef enum logic [2:0]
    {
        SQRT_INIT    = 3'b000,
        SQRT_IDLE    = 3'b001,
        SQRT_NORM    = 3'b010,
        SQRT_ITER    = 3'b011,
        SQRT_ROUND   = 3'b100,
        SQRT_DONE    = 3'b111
    } flp_sqrt_state_t;

    typedef enum logic [2:0] {
        AXI_IDLE    = 3'b000,
        AXI_RD_ADDR = 3'b001,
        AXI_RD_DATA = 3'b010,
        AXI_WR_ADDR = 3'b011,
        AXI_WR_DATA = 3'b100,
        AXI_WR_RESP = 3'b101,
        AXI_FLUSH   = 3'b110
    } axi_state_t;

    typedef enum logic [1:0] {
        FIXED    = 2'b00,
        INCR     = 2'b01,
        WRAP     = 2'b10,
        RESERVED = 2'b11
    } axi_burst_t;

    typedef enum logic [2:0] {
        AXI_OKAY        = 3'b000,
        AXI_EXOKAY      = 3'b001,
        AXI_SLVERR      = 3'b010,
        AXI_DECERR      = 3'b011,
        AXI_PREFETCH    = 3'b100,
        AXI_TRANSFAULT  = 3'b101,
        AXI_OKAYDIRTY   = 3'b110,
        AXI_RESERVED    = 3'b111
    } axi_resp_t;
    
    typedef enum logic [1:0] {
        FENCE_IDLE          = 2'b00, 
        FENCE_FLUSH         = 2'b01, 
        FENCE_INVALIDATE    = 2'b10
    } fence_state_t;

    typedef enum logic [1:0] {
        OFF     = 2'b00,
        TOR     = 2'b01,
        NA4     = 2'b10,
        NAPOT   = 2'b11
    } pmp_address_matching_mode_t;

    typedef enum logic [3:0] {
        Bare    = 4'd0,
        Sv32    = 4'd1,
        Sv39    = 4'd8,
        Sv48    = 4'd9,
        Sv57    = 4'd10
    } vm_mode_t;

    typedef enum logic {
        PTW_IDLE, 
        PTW_READ
    } ptw_state_t;



    parameter int   INSTR_WIDTH             = 32;
    parameter int   FINAL_DATA_WIDTH        = `XLEN;
    parameter int   PMP_ENTRIES             = 16;
    parameter int   TLB_ENTRIES             = 8;
    parameter int   REG_ADDR_WIDTH          = 5;
    parameter int   FINAL_ALU_SUB_CONTROL_WIDTH = 2;
    parameter int   FINAL_FPU_STAGES        = 4;
    parameter int   PMP_ADDR_W              = FINAL_DATA_WIDTH == 64 ? 54 : 32;
    parameter int   PMP_PA_W                = PMP_ADDR_W + 2;
    parameter int   MMU_IDX_W               = FINAL_DATA_WIDTH == 64 ? 9  : 10;
    parameter int   MMU_VPN_W               = FINAL_DATA_WIDTH == 64 ? 45 : 20;
    parameter int   MMU_PPN_W               = FINAL_DATA_WIDTH == 64 ? 44 : 22;
    parameter int   MMU_PA_W                = MMU_PPN_W + 12;
    parameter int   MMU_ASID_W              = FINAL_DATA_WIDTH == 64 ? 16 : 9;
    parameter int   MMU_PTE_OFF_W           = FINAL_DATA_WIDTH == 64 ? 3  : 2;
    parameter int   FINAL_ADDR_WIDTH        = 17;
    parameter flp_t FINAL_PRECISION         = DOUBLE;
    parameter int   FINAL_FLP_WIDTH         = (FINAL_PRECISION == SINGLE) ? 32 : 64;
    parameter int   CLK_PERIOD              = 10;
    parameter int   CACHE_TOTAL_LINES       = (2 ** 5);                          
    parameter int   CACHE_WAY               = 1;
    parameter int   CACHE_LINE_WORDS        = 4;                           
    parameter bit   ICACHE_READ_ONLY        = 1'b1;
    parameter bit   DCACHE_READ_ONLY        = 1'b0;                         
    parameter int   CACHE_AXI_SIZE          = 4;

    typedef struct packed {
        logic [63:0] MemBase;
        logic [5:0]  MemLog2;
        logic [63:0] RomBase;
        logic [5:0]  RomLog2;
        logic [63:0] IoBase;
        logic [63:0] IoLimit;
    } pma_map_t;

    parameter int   SOC_ADDR_WIDTH          = 32;
    parameter int   SOC_DRAM_LOG2           = 26;
    parameter logic [63:0] SOC_DRAM_BASE    = 64'h8000_0000;
    parameter logic [63:0] SOC_ROM_BASE     = 64'h0000_1000;
    parameter int   SOC_ROM_LOG2            = 12;
    parameter logic [63:0] SOC_IO_BASE      = 64'h0010_0000;
    parameter logic [63:0] SOC_IO_LIMIT     = 64'h1000_1000;
    parameter logic [63:0] SOC_RESET_VECTOR = SOC_ROM_BASE;
    parameter logic [63:0] BENCH_RESET_VECTOR = 64'h0;
    parameter logic [31:0] SOC_FINISHER_BASE = 32'h0010_0000;
    parameter logic [31:0] SOC_CLINT_BASE    = 32'h0200_0000;
    parameter logic [31:0] SOC_PLIC_BASE     = 32'h0C00_0000;
    parameter logic [31:0] SOC_UART_BASE     = 32'h1000_0000;
    parameter int   SOC_FINISHER_LOG2       = 12;
    parameter int   SOC_CLINT_LOG2          = 16;
    parameter int   SOC_PLIC_LOG2           = 26;
    parameter int   SOC_UART_LOG2           = 8;
    parameter int   SOC_TIMEBASE_DIV        = 1;
    parameter int   SOC_PCLK_DIV            = 1;
    parameter int   PLIC_SOURCES            = 31;
    parameter int   PLIC_PRIO_W             = 3;
    parameter int   UART_RX_DEPTH           = 16;
    parameter int   UART_PLIC_SOURCE        = 10;

    parameter pma_map_t BENCH_MAP = '{MemBase: 64'h0, MemLog2: 6'(FINAL_ADDR_WIDTH), RomBase: 64'h0, RomLog2: 6'd0,
                                      IoBase: 64'h0, IoLimit: 64'h0};
    parameter pma_map_t VIRT_MAP  = '{MemBase: SOC_DRAM_BASE, MemLog2: 6'(SOC_DRAM_LOG2), RomBase: SOC_ROM_BASE,
                                      RomLog2: 6'(SOC_ROM_LOG2), IoBase: SOC_IO_BASE, IoLimit: SOC_IO_LIMIT};

    // Page-table levels of a satp mode; Bare has none.
    function automatic int vm_levels(vm_mode_t mode);
        // Returns the page-table level count of each satp mode.
        case (mode)
            Sv32:    return 2;
            Sv39:    return 3;
            Sv48:    return 4;
            Sv57:    return 5;
            default: return 0;
        endcase
    endfunction

    // Virtual address width of a satp mode: 32 / 39 / 48 / 57.
    function automatic int vm_va_bits(vm_mode_t mode);
        return 12 + vm_levels(mode) * MMU_IDX_W;
    endfunction

endpackage:shared_pkg
