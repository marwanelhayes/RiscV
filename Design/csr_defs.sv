// =============================================================================
// csr_defs.sv
// -----------------------------------------------------------------------------
// CSR bit positions and interrupt-related constants for RISC-V (M, S and U mode).
//
// Responsibilities:
//   - Define bit positions inside mstatus, mie/mip and mtvec
//   - Define interrupt cause values for timer, software, and external interrupts
//   - Define MTVEC mode encodings (direct vs vectored)
//
// Only positions and small values live here. Masks depend on XLEN, so they
// are built from these positions inside the modules that use them.
// =============================================================================

// MSTATUS bit positions
`define MIE 3     // Machine Interrupt Enable bit
`define MPIE 7    // Machine Interrupt Previous Enable bit
`define MPPS 11   // Machine Previous Privilege Start bit
`define MPPE 12   // Machine Previous Privilege End bit
`define FSS 13    // Floating-point Status Start bit
`define FSE 14    // Floating-point Status End bit
`define SIE 1     // Supervisor Interrupt Enable bit
`define SPIE 5    // Supervisor Previous Interrupt Enable bit
`define SPP 8     // Supervisor Previous Privilege bit
`define MPRV 17   // Modify PRiVilege bit
`define SUM 18    // Supervisor User Memory access bit
`define MXR 19    // Make eXecutable Readable bit
`define TVM 20    // Trap Virtual Memory bit (satp, SFENCE.VMA illegal in S)
`define TW 21     // Timeout Wait bit (WFI illegal in U-mode)
`define TSR 22    // Trap SRET bit (SRET illegal in S-mode)
`define UXLS 32   // U-mode XLEN Start bit (RV64 only)
`define UXLE 33   // U-mode XLEN End bit (RV64 only)
`define SXLS 34   // S-mode XLEN Start bit (RV64 only)

// menvcfg / senvcfg and satp (RV32) bit positions
`define FIOM 0         // Fence of I/O implies Memory (writable, no effect)
`define SATP32_MODE 31 // satp.MODE on RV32 (1 = Sv32)

// PMP configuration byte
`define PMP_R 0
`define PMP_W 1
`define PMP_X 2
`define PMP_AS 3
`define PMP_AE 4
`define PMP_L 7
`define PMP_OFF   2'b00
`define PMP_TOR   2'b01
`define PMP_NA4   2'b10
`define PMP_NAPOT 2'b11

// mcounteren bit positions
`define CY 0      // cycle
`define TM 1      // time
`define IR 2      // instret

// Interrupt enable / pending bit positions in mie and mip
`define MT_I 7  // Machine Timer Interrupt bit
`define MS_I 3  // Machine Software Interrupt bit
`define ME_I 11 // Machine External Interrupt bit
`define SS_I 1  // Supervisor Software Interrupt bit
`define ST_I 5  // Supervisor Timer Interrupt bit
`define SE_I 9  // Supervisor External Interrupt bit

// MTVEC mode range
`define MTVEC_MODE_END 1
`define MTVEC_MODE_START 0

// MTVEC mode encoding
`define MTVEC_DIRECT 2'b00
`define MTVEC_VECTORED 2'b01

// Machine interrupt cause values (mcause without the interrupt bit)
`define MACHINE_SOFTWARE_INTERRUPT_CAUSE 3
`define MACHINE_TIMER_INTERRUPT_CAUSE 7
`define MACHINE_EXTERNAL_INTERRUPT_CAUSE 11

// misa extension bits
`define MISA_A 0
`define MISA_F 5
`define MISA_I 8
`define MISA_M 12
`define MISA_S 18
`define MISA_U 20
