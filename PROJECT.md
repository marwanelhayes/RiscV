# RISC-V 5-Stage Pipeline Processor Project

## Project Overview

This is a complete RISC-V 5-stage pipeline processor implementation with:
- RV32I base integer instruction set
- RV32M multiply/divide extension
- RV32A atomics (LR/SC, AMO*; .D on RV64)
- RV32F single-precision floating-point extension
- Machine-mode CSR support
- Instruction and Data Cache (configurable set-associativity)
- Full UVM verification environment

## Directory Structure

```
RiscV/
├── Design/                          # RTL Design Files (SystemVerilog), files.f per folder
│   ├── Common/                     # shared_pkg.sv (types, enums, parameters), risc_mux2/3/4.sv
│   ├── Core/
│   │   ├── riscv_processor.sv      # Top-level processor integration
│   │   ├── Pipeline/               # fetch/decode/execute/memory/wb stages, hazard_unit, control unit,
│   │   │                           #   opcode/alu decoders, ALU, reg file, pc_adder, divider
│   │   ├── Csr/                    # csr_file.sv, csr_defs.sv (CSR register definitions and masks)
│   │   ├── Mmu/                    # tlb.sv, ptw.sv, pmp.sv
│   │   ├── Cache/                  # cache.sv (L1 I/D cache), amo_unit.sv
│   │   └── Fpu/                    # risc_fpu, flp_add_sub/mul/div/sqrt, fpu_decoder, fp_reg_file,
│   │                               #   lzc_wr, wallace_tree
│   └── Models/                     # risc_instruction_memory, risc_data_memory, risc_mem (bench memories)
│
├── Verification/                   # UVM Verification Environment, files.f per folder
│   ├── Common/                     # tb_base_pkg.sv
│   ├── Protocol/                   # AXI assertions, AXI interface, random stall
│   ├── Reference/                  # riscv_iss_pkg, vm_ref_pkg, flp_ref_pkg, spike/ (DPI), fpu_dpi/ (DPI)
│   └── Core/
│       ├── Risc/                   # Full processor verification (risc_top, risc_interface, risc_test_pkg, ...)
│       ├── Fetch/                  # Fetch stage verification (top, interface, item, driver, monitor,
│       │                           #   seq, agent, env, scoreboard, subscriber, config, predictor,
│       │                           #   reg_block RAL of the instruction ROM, mem_checker, test)
│       ├── Decode/                 # Decode stage verification (+ GPR/FPR RAL)
│       ├── Execute/                # Execute stage verification
│       ├── Memory/                 # Memory stage verification (+ data RAM RAL, cache SVA)
│       ├── WriteBack/              # Write-back stage verification
│       ├── FPU/                    # FPU verification
│       ├── CSR/                    # CSR verification (+ CSR RAL)
│       ├── Hazard/                 # Hazard unit verification
│       ├── Tlb/  Ptw/  Pmp/        # MMU unit environments
│       └── Compliance/             # riscv-tests style directed programs and linker scripts
│
├── Program/                     # Test program generation and builders
│   ├── riscv_testcase_generator.py  # Python test generator
│   ├── build_tests.py           # riscv-tests builder
│   ├── fpu_golden.py            # FPU golden model
│   └── Dump/                    # Generator outputs (hex1.v, binary1.txt, ...)
│
├── Scripts/                    # Questa do files, regress.sh, synth.sh, untrack.sh
│
├── Documentation/
│   ├── Spec/                    # Reference PDFs, Linux-boot specs
│   ├── Notes/                   # Plans, CODE_STYLE.md, COMMENTING_STYLE.md, verification notes
│   └── RiscV block diagram.png
│
├── ThirdParty/                 # External sources (gitignored)
├── Scratch/                    # Run outputs (gitignored)
└── README.md                  # Project README
```

## Pipeline Architecture

### 5-Stage Pipeline
1. **Fetch (F)**: Instruction fetch from memory, PC+4 calculation
2. **Decode (D)**: Instruction decode, register read, immediate extraction
3. **Execute (E)**: ALU/FPU execution, branch comparison, address calculation
4. **Memory (M)**: Data memory access for loads/stores
5. **Write-Back (W)**: Register file update, PC selection

### Key Features
- **Hazard Detection**: Load-use stall, branch stall, FPU busy stall
- **Forwarding**: GPR and FPR forwarding from MEM and WB stages
- **Control Flow**: JAL, JALR, conditional branches
- **Interrupts**: Machine timer, software, and external interrupts
- **Traps**: Exception and trap handling via CSR
- **L1 Cache**: Configurable instruction/data cache with set-associativity

## Design Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| DATA_WIDTH | 32 | Data path width |
| ADDR_WIDTH | 10 | Address space (`FINAL_ADDR_WIDTH`, configurable) |
| PRECISION | SINGLE | Floating-point precision |
| STAGES | 4 | FPU pipeline stages |
| CACHE_LINES | 32 | L1 cache lines (configurable) |
| CACHE_WAY | 16 | Cache associativity (1=direct-mapped) |
| CACHE_WORDS | 4 | Words per cache line |

## Instruction Extensions

- **RV32I**: Base integer ISA (ADD, SUB, AND, OR, XOR, SLT, shifts, etc.)
- **RV32M**: Multiply/Divide extension (MUL, DIV, REM, etc.)
- **RV32A**: Atomics (LR/SC with a one-entry reservation, AMOSWAP/ADD/XOR/AND/OR/MIN/MAX/MINU/MAXU as a D-cache read-modify-write in MEM)
- **RV32F**: Single-precision floating-point (FADD, FMUL, FCVT, etc.)

## Verification Strategy

Each pipeline stage has a complete UVM verification environment with:
- **Agent**: Driver, Monitor, Sequencer
- **Sequence**: Randomized stimulus generation
- **Scoreboard**: Expected vs actual comparison
- **Subscriber**: Coverage collection
- **Environment**: Integration of all components
- **UVM RAL**: mirror + backdoor checks of every stage-owned storage (instruction ROM, GPR/FPR files, CSR file, data RAM); see `README.md`

## Build and Simulation

See `Scripts/README.md` (`Scripts/compile.do` + one `sim_*.do` per environment).

## Documentation

- `Documentation/Notes/COMMENTING_STYLE.md`: Detailed commenting conventions
- `Documentation/Notes/CODE_STYLE.md`: Code style guide