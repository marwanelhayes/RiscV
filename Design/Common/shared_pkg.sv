// =============================================================================
// shared_pkg.sv
// -----------------------------------------------------------------------------
// Shared package containing all common data types, enums, parameters, and
// constants used across both design and verification.
//
// Responsibilities:
//   - Define RISC-V opcode, ALU operation, and branch type enumerations
//   - Define GPR and FPR register indices
//   - Define CSR register indices and trap cause codes
//   - Define floating-point operation types and rounding modes
//   - Define pipeline state machine types for FPU operations
//   - Provide global design parameters (data width, address width, precision)
// =============================================================================
// XLEN is chosen at compile time: vlog +define+XLEN=64 builds the RV64 core.
`ifndef XLEN
    `define XLEN 32
`endif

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
        MISC_MEM     = 7'b000_1111 ,   // FENCE and FENCE.I
        OP_IMM_32    = 7'b001_1011 ,   // RV64 only: ADDIW, SLLIW, SRLIW, SRAIW
        OP_32        = 7'b011_1011 ,   // RV64 only: ADDW ... REMUW
        AMO          = 7'b010_1111 ,   // A extension: LR, SC, AMO*
        CSR          = 7'b111_0011 ,
        FLOATING_PT  = 7'b101_0011 ,
        LOAD_FP      = 7'b000_0111 ,   // FLW (Unpriv F, single-precision load and store)
        STORE_FP     = 7'b010_0111 ,   // FSW
        FMADD        = 7'b100_0011 ,   // fused multiply-add family (Unpriv F)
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
        senvcfg     = 12'h10A ,  // reads zero
        stimecmp    = 12'h14D ,  // Sstc
        stimecmph   = 12'h15D ,  // Sstc, RV32 only
        sscratch    = 12'h140 ,
        sepc        = 12'h141 ,
        scause      = 12'h142 ,
        stval       = 12'h143 ,
        sip         = 12'h144 ,
        satp        = 12'h180 ,  // Sv32 on RV32, read-zero on RV64
        mstatus     = 12'h300 ,
        misa        = 12'h301 ,
        medeleg     = 12'h302 ,
        mideleg     = 12'h303 ,
        mie         = 12'h304 ,
        mtvec       = 12'h305 ,
        mcounteren  = 12'h306 ,
        menvcfg     = 12'h30A ,  // reads zero
        menvcfgh    = 12'h31A ,  // RV32 only, reads zero
        mscratch    = 12'h340 ,
        mepc        = 12'h341 ,
        mcause      = 12'h342 ,
        mtval       = 12'h343 ,
        mip         = 12'h344 , 
        mstatush    = 12'h310 ,  // RV32 only, reads zero
        medelegh    = 12'h312 ,  // RV32 only, reads zero
        pmpcfg0     = 12'h3A0 ,
        pmpaddr0    = 12'h3B0 ,
        mcycle      = 12'hB00 ,
        minstret    = 12'hB02 ,
        mcycleh     = 12'hB80 ,  // RV32 only
        minstreth   = 12'hB82 ,  // RV32 only
        cycle       = 12'hC00 ,  // read-only alias of mcycle
        time_csr    = 12'hC01 ,  // read-only MTime ("time" is an SV keyword)
        instret     = 12'hC02 ,  // read-only alias of minstret
        cycleh      = 12'hC80 ,  // RV32 only, read-only alias of mcycleh
        timeh_csr   = 12'hC81 ,  // RV32 only, read-only MTime[63:32]
        instreth    = 12'hC82 ,  // RV32 only, read-only alias of minstreth
        tselect     = 12'h7A0 ,  // Sdtrig trigger CSRs (RISC-V Debug spec): zero triggers implemented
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
        D   = 3'b011 ,   // RV64 only
        BU  = 3'b100 , 
        HWU = 3'b101 ,
        WU  = 3'b110     // RV64 only
    } load_store_t;

    // A extension: the values are the funct5 field (instruction bits 31:27)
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
        DOUBLE = 1'b1 // Implemented except in the square root operation
    } flp_t;

    typedef enum bit 
    {
        ADD_FLP   = 1'b0,
        SUB_FLP   = 1'b1
    } mode_t;

    typedef enum logic [2:0] 
    {
        RNE     = 3'b000, // toward nearest, ties to even
        RTZ     = 3'b001, // toward zero
        RDN     = 3'b010, // toward -∞ (round down)
        RUP     = 3'b011, // toward +∞ (round up)
        RMM     = 3'b100, // toward nearest, ties to max magnitude
        DYN     = 3'b111  // dynamic rounding mode
    } round_mode_t;

    // Accrued exception flags, fflags bits 4..0 (Unpriv F, "Floating-Point Control and Status Register")
    typedef struct packed
    {
        logic NV;   // invalid operation
        logic DZ;   // divide by zero
        logic OF;   // overflow
        logic UF;   // underflow
        logic NX;   // inexact
    } fflags_t;

    // Misaligned load/store sequencing: low part, high part, low-part write of a crossing store
    typedef enum logic [1:0]
    {
        MisLo,
        MisHi,
        MisLoWr
    } mis_state_t;

    typedef enum logic [1:0]
    {
        ADD_FPU      = 2'b00,
        SUB_FPU      = 2'b01,
        MUL_FPU      = 2'b10,
        DIV_FPU      = 2'b11
    } fpu_mode_t;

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
        FCVT_L_S    = 25    ,   // RV64 only
        FCVT_LU_S   = 26    ,   // RV64 only
        FCVT_S_L    = 27    ,   // RV64 only
        FCVT_S_LU   = 28        // RV64 only
    } fpu_operation_t;

    typedef enum logic [1:0]
    {
        FPUToReg = 2'b00,
        RegToFPU = 2'b01,
        FPUToFPU = 2'b10
    } move_operation_t;

    typedef enum logic [2:0]
    {
        INIT    = 3'b000,
        IDLE    = 3'b001,
        SPLIT   = 3'b010,
        ALIGN   = 3'b011,
        TRUEADD = 3'b111,
        TRUESUB = 3'b100,
        DONE    = 3'b101
    } flp_add_sub_state_t;

    typedef enum logic [2:0]
    {
        INIT_MUL  = 3'b000,
        IDLE_MUL  = 3'b001,
        SPLIT_MUL = 3'b010,
        MUL_MUL   = 3'b011,
        ROUND_MUL = 3'b100,
        DONE_MUL  = 3'b101
    } flp_mul_state_t;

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
        SQRT_NORM    = 3'b010,     // normalise and scale the radicand
        SQRT_ITER    = 3'b011,     // one root bit per cycle
        SQRT_ROUND   = 3'b100,     // final rounding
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

    // satp.MODE encodings (Priv §12.1.11, Table "encoding of satp MODE field")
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



    // Parameter declaration section for clean code and easy modification
    // You can modify these parameters to change the design specifications
    // These parameters are used across the design and verification packages, so changing them here will reflect in all the relevant files     
    parameter int   ALU_OP                      = 4;
    parameter int   INSTR_WIDTH                 = 32;                               // Instructions are 32-bit at any XLEN
    parameter int   FINAL_DATA_WIDTH            = `XLEN;                            // XLEN: 32 or 64
    parameter int   PMP_ENTRIES                 = 16;
    parameter int   TLB_ENTRIES                 = 8;                                // ITLB and DTLB entries each (fully associative)
    parameter int   REG_ADDR_WIDTH              = 5;                                // Register index width (32 integer / 32 FP registers)
    parameter int   FINAL_ALU_SUB_CONTROL_WIDTH = 2;
    parameter int   FINAL_FPU_STAGES            = 4;                                // FPU mul/div/sqrt pipeline stages
    parameter int   PMP_ADDR_W                  = FINAL_DATA_WIDTH == 64 ? 54 : 32;
    parameter int   PMP_PA_W                    = PMP_ADDR_W + 2;
    parameter int   MMU_IDX_W                   = FINAL_DATA_WIDTH == 64 ? 9  : 10; // VPN bits per level (Priv §12.3, §12.4)
    parameter int   MMU_VPN_W                   = FINAL_DATA_WIDTH == 64 ? 45 : 20; // widest VPN: Sv57 / Sv32
    parameter int   MMU_PPN_W                   = FINAL_DATA_WIDTH == 64 ? 44 : 22; // PTE and satp PPN
    parameter int   MMU_PA_W                    = MMU_PPN_W + 12;                   // translated PA: 56 / 34
    parameter int   MMU_ASID_W                  = FINAL_DATA_WIDTH == 64 ? 16 : 9;  // ASIDMAX (Priv §12.1.11)
    parameter int   MMU_PTE_OFF_W               = FINAL_DATA_WIDTH == 64 ? 3  : 2;  // log2 of the PTE size in bytes
    parameter int   FINAL_ADDR_WIDTH            = 17;                               // Physical address width (128 KiB per memory)
    parameter flp_t FINAL_PRECISION             = SINGLE;
    parameter int   FINAL_FLP_WIDTH             = (FINAL_PRECISION == SINGLE) ? 32 : 64;
    parameter int   FINAL_FLP_EXP_BITS          = (FINAL_PRECISION == SINGLE) ? 8  : 11;
    parameter int   FINAL_FLP_FRAC_BITS         = (FINAL_PRECISION == SINGLE) ? 23 : 52;
    parameter int   FINAL_FLP_BIAS              = (FINAL_PRECISION == SINGLE) ? 127: 1023;
    parameter int   CLK_PERIOD                  = 10;
    parameter int   CACHE_TOTAL_LINES           = (2 ** 5);
    parameter int   CACHE_WAY                   = 1;
    parameter int   CACHE_LINE_WORDS            = 4;
    parameter bit   ICACHE_READ_ONLY            = 1'b1;
    parameter bit   DCACHE_READ_ONLY            = 1'b0;
    parameter int   CACHE_AXI_SIZE              = 4;

    // ── Platform memory maps (Priv §3.6 PMA; B7) ─────────────────────────
    // Lookup order in pma.sv: I/O window, then ROM, then main memory.
    typedef struct packed {
        logic [63:0] MemBase;                       // main memory: cacheable, executable, writable, AMO + LR/SC
        logic [5:0]  MemLog2;                       // main memory size = 2**MemLog2 bytes
        logic [63:0] RomBase;                       // boot ROM: cacheable, executable, read-only
        logic [5:0]  RomLog2;                       // 0 = no ROM
        logic [63:0] IoBase;                        // I/O window [IoBase, IoLimit): uncached, no execute, no AMO/LR/SC
        logic [63:0] IoLimit;                       // IoBase == IoLimit: no I/O window
    } pma_map_t;

    // SoC (QEMU virt map, hw/riscv/virt.c virt_memmap[])
    parameter int          SOC_ADDR_WIDTH     = 32;            // SoC physical bus width
    parameter int          SOC_DRAM_LOG2      = 26;            // 64 MiB DRAM
    parameter logic [63:0] SOC_DRAM_BASE      = 64'h8000_0000;
    parameter logic [63:0] SOC_ROM_BASE       = 64'h0000_1000;
    parameter int          SOC_ROM_LOG2       = 12;            // 4 KiB boot ROM
    parameter logic [63:0] SOC_IO_BASE        = 64'h0010_0000; // first device (finisher)
    parameter logic [63:0] SOC_IO_LIMIT       = 64'h1000_1000; // end of the UART page
    parameter logic [63:0] SOC_RESET_VECTOR   = SOC_ROM_BASE;
    parameter logic [63:0] BENCH_RESET_VECTOR = 64'h0;         // bench programs start at 0
    parameter logic [31:0] SOC_FINISHER_BASE  = 32'h0010_0000; // 4 KiB, sifive,test0
    parameter logic [31:0] SOC_CLINT_BASE     = 32'h0200_0000; // 64 KiB, ACLINT MSWI + MTIMER
    parameter logic [31:0] SOC_PLIC_BASE      = 32'h0C00_0000; // 64 MiB
    parameter logic [31:0] SOC_UART_BASE      = 32'h1000_0000; // 256 B, ns16550a
    parameter int          SOC_FINISHER_LOG2  = 12;            // device windows (log2 bytes) = APB offset widths
    parameter int          SOC_CLINT_LOG2     = 16;
    parameter int          SOC_PLIC_LOG2      = 26;
    parameter int          SOC_UART_LOG2      = 8;
    parameter int          SOC_TIMEBASE_DIV   = 1;             // mtime ticks every SOC_TIMEBASE_DIV clocks (DT timebase-frequency)
    parameter int          PLIC_SOURCES       = 31;            // interrupt sources 1..31 (DT riscv,ndev)
    parameter int          PLIC_PRIO_W        = 3;             // priority bits per source
    parameter int          UART_RX_DEPTH      = 16;            // UART receive FIFO bytes
    parameter int          UART_PLIC_SOURCE   = 10;            // UART interrupt source (QEMU virt UART0_IRQ)

    // Bench map: one RAM at 0 of 2**FINAL_ADDR_WIDTH bytes, no ROM, no I/O (today's rule)
    parameter pma_map_t BENCH_MAP      = '{MemBase: 64'h0, MemLog2: 6'(FINAL_ADDR_WIDTH), RomBase: 64'h0, RomLog2: 6'd0,
                                           IoBase: 64'h0, IoLimit: 64'h0};
    // SoC map
    parameter pma_map_t VIRT_MAP       = '{MemBase: SOC_DRAM_BASE, MemLog2: 6'(SOC_DRAM_LOG2), RomBase: SOC_ROM_BASE,
                                           RomLog2: 6'(SOC_ROM_LOG2), IoBase: SOC_IO_BASE, IoLimit: SOC_IO_LIMIT};

    // ── Verification reference image path ─────────────────────────────────
    // Used by the instruction-memory model, predictors and scoreboards so
    // they all load the same program image. Relative to the simulation
    // working directory (Scratch/syn, see Scripts/synth.sh).
    parameter string    INSTR_MEM_PATH = "../../Program/Dump/binary1.txt";

    // Page-table levels of a satp mode (Priv §12.3-§12.6); Bare has none
    function automatic int vm_levels(vm_mode_t mode);
        case (mode)
            Sv32:    return 2;
            Sv39:    return 3;
            Sv48:    return 4;
            Sv57:    return 5;
            default: return 0;
        endcase
    endfunction

    // Virtual address width of a satp mode: 32 / 39 / 48 / 57
    function automatic int vm_va_bits(vm_mode_t mode);
        return 12 + vm_levels(mode) * MMU_IDX_W;
    endfunction

endpackage:shared_pkg
