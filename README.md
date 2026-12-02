# RISC-V Processor Repository Guide

This repository contains a custom SystemVerilog RISC-V processor implementation, UVM-based verification environments for both the full core and individual stages, a Python random test-case generator, and checked-in simulator/synthesis artifacts.

The goal of this README is fast orientation: if you return later to modify, debug, verify, or extend the design, this file should get you to the right place quickly.

## What Is In This Repo

- `Design/`: RTL for the processor, memories, CSR block, hazard logic, ALU, FPU, and pipeline stages.
- `Verification/`: UVM environments for the full processor and for individual blocks/stages.
- `Program/`: random RISC-V program generator, riscv-tests builder and FPU golden model; generator outputs go to `Program/Dump/`.
- `Scripts/`: Questa `do` scripts, `regress.sh`, `synth.sh`, `untrack.sh`.
- `Documentation/`: `Spec/` (reference PDFs and Linux-boot specs) and `Notes/` (plans, style guides, verification notes).
- `ThirdParty/`: external sources (git-ignored).
- `Scratch/`: all run outputs (git-ignored, wiped at the start of each `regress.sh` run).

## Design Summary

The top-level RTL is [`Design/Core/riscv_processor.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/riscv_processor.sv). It instantiates a classic pipelined integer core plus CSR and floating-point support:

- `fetch_stage`
- `decode_stage`
- `execute_stage`
- `memory_stage`
- `wb_stage`
- `hazard_unit`

Key shared types and global parameters live in [`Design/Common/shared_pkg.sv`](/home/marwan-ahmed/Work/RiscV/Design/Common/shared_pkg.sv). This is the first file to read before making design or verification changes because it defines:

- ISA enums such as `opcode_t`, `alu_operation_t`, `csr_t`, `fpu_operation_t`
- register enums (`gpr_t`, `fpr_t`)
- trap encodings
- global parameters such as:
  - `FINAL_DATA_WIDTH = 32`
  - `FINAL_ADDR_WIDTH = 10`
  - `FINAL_PRECISION = SINGLE`
  - `CLK_PERIOD = 10`

## Supported Functionality

From the checked-in RTL and decoder definitions, the design appears to target:

- RV32 integer execution
- branch/jump handling
- load/store operations
- M-extension integer multiply/divide operations
- CSR/system instructions
- single-precision floating-point operations
- L1 instruction and data cache with configurable associativity

Architectural behaviour worth knowing:

> RTL fixes made during the UVM RAL work, each approved by the owner before the edit: `risc_mem.sv` (x0), `csr_file.sv` + `shared_pkg.sv` (CSR rules, `mcycle` at `0xB00`), `decode_stage.sv` (read-only CSR write trap), `flp_mul.sv` / `flp_div.sv` / `flp_add_sub.sv` (IEEE subnormals and rounding), `cache.sv` (true LRU, header comments). Verification models were updated to match.

- `x0` is hardwired to zero (`risc_mem.sv` ignores writes to it).
- CSRs: `mcycle` (`0xB00`) counts every cycle; a CSR write in the same cycle wins. `cycle` (`0xC00`) is a read-only alias of `mcycle`. A CSR instruction that writes the read-only address space (`addr[11:10] == 2'b11`: `cycle`, `mhartid`, `mvendorid`) raises an illegal-instruction exception (detected in `decode_stage`). `misa` and `mip` ignore software writes; `medeleg`/`mideleg` stay 0 (M-mode only).
- Caches (WAY > 1) replace an invalid way first, otherwise the true LRU way of the set (per-set age ranks updated on every hit and completed refill).
- FADD/FSUB/FMUL/FDIV (and the compares/min/max built on the subtractor) produce IEEE 754 subnormal results (no flush-to-zero) and honour all rounding modes, including overflow to max-finite for RTZ/RDN/RUP. `DYN` is treated as RNE inside the units.
- The FPU status outputs are not IEEE `fflags`: `Underflow` means "non-zero operands gave a zero result" and `Overflow` means "finite operands gave infinity".

The floating-point path includes modules such as:

- [`Design/Core/Fpu/risc_fpu.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/risc_fpu.sv)
- [`Design/Core/Fpu/flp_add_sub.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/flp_add_sub.sv)
- [`Design/Core/Fpu/flp_mul.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/flp_mul.sv)
- [`Design/Core/Fpu/flp_div.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/flp_div.sv)
- [`Design/Core/Fpu/flp_sqrt.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/flp_sqrt.sv)
- [`Design/Core/Fpu/fpu_decoder.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/fpu_decoder.sv)

The execute stage is the main integration point for ALU, CSR, forwarding, branch decision, trap generation, and FPU handoff:

- [`Design/Core/Pipeline/execute_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/execute_stage.sv)

## Fast File Map

If you need to work on a specific topic, start here:

- Core integration: [`Design/Core/riscv_processor.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/riscv_processor.sv)
- Global types/constants: [`Design/Common/shared_pkg.sv`](/home/marwan-ahmed/Work/RiscV/Design/Common/shared_pkg.sv)
- Fetch logic: [`Design/Core/Pipeline/fetch_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/fetch_stage.sv)
- Decode/control path: [`Design/Core/Pipeline/decode_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/decode_stage.sv), [`Design/Core/Pipeline/opcode_decoder.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/opcode_decoder.sv), [`Design/Core/Pipeline/alu_decoder.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/alu_decoder.sv), [`Design/Core/Fpu/fpu_decoder.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/fpu_decoder.sv), [`Design/Core/Pipeline/risc_control_unit.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/risc_control_unit.sv)
- Execute path: [`Design/Core/Pipeline/execute_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/execute_stage.sv), [`Design/Core/Pipeline/risc_alu.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/risc_alu.sv), [`Design/Core/Csr/csr_file.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Csr/csr_file.sv)
- Memory/writeback: [`Design/Core/Pipeline/memory_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/memory_stage.sv), [`Design/Core/Pipeline/wb_stage.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/wb_stage.sv), [`Design/Models/risc_data_memory.sv`](/home/marwan-ahmed/Work/RiscV/Design/Models/risc_data_memory.sv), [`Design/Models/risc_instruction_memory.sv`](/home/marwan-ahmed/Work/RiscV/Design/Models/risc_instruction_memory.sv)
- Hazard/forwarding: [`Design/Core/Pipeline/hazard_unit.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/hazard_unit.sv)
- Cache: [`Design/Core/Cache/cache.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Cache/cache.sv) (L1 instruction/data cache)
- Integer register files: [`Design/Core/Pipeline/risc_reg_file.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Pipeline/risc_reg_file.sv), [`Design/Core/Fpu/fp_reg_file.sv`](/home/marwan-ahmed/Work/RiscV/Design/Core/Fpu/fp_reg_file.sv)

## Verification Structure

`Verification/` is organized by block:

- `Core/Fetch/`
- `Core/Decode/`
- `Core/Execute/`
- `Core/Memory/`
- `Core/WriteBack/`
- `Core/Hazard/`
- `Core/CSR/`
- `Core/FPU/`
- `Core/Risc/` for full-processor verification

Each block directory follows a repeated UVM structure:

- `*_interface.sv`
- `*_config_pkg.sv`
- `*_item_pkg.sv`
- `*_driver_pkg.sv`
- `*_monitor_pkg.sv`
- `*_predictor_pkg.sv`
- `*_scoreboard_pkg.sv`
- `*_subscriber_pkg.sv`
- `*_seq_pkg.sv`
- `*_agent_pkg.sv`
- `*_env_pkg.sv`
- `*_test_pkg.sv`
- `*_top.sv`
- RAL packages where the stage owns storage (see below)

Main simulation entry points:

- Full core: [`Verification/Core/Risc/risc_top.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/risc_top.sv)
- Execute stage: [`Verification/Core/Execute/execute_top.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Execute/execute_top.sv)
- Fetch stage: [`Verification/Core/Fetch/fetch_top.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Fetch/fetch_top.sv)
- Memory stage: [`Verification/Core/Memory/mem_top.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Memory/mem_top.sv)

The full-core UVM test binds internal wrappers into the DUT so individual pipeline stage activity can be observed from one top-level run:

- [`Verification/Core/Risc/fetch_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/fetch_wr.sv)
- [`Verification/Core/Risc/decode_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/decode_wr.sv)
- [`Verification/Core/Risc/execute_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/execute_wr.sv)
- [`Verification/Core/Risc/memory_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/memory_wr.sv)
- [`Verification/Core/Risc/wb_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/wb_wr.sv)
- [`Verification/Core/Risc/hazard_wr.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/hazard_wr.sv)

## UVM RAL (Register Abstraction Layer)

Every storage element a stand-alone stage environment can see is modelled with UVM RAL and checked through the backdoor (`uvm_hdl_read`; needs `-voptargs=+acc`, already passed by every `sim_*.do`). None of these storages sits behind a register bus, so there is no frontdoor adapter: each model is a mirror plus a backdoor checker.

| Env | RAL model | DUT storage (backdoor path) | Checker |
|-----|-----------|-----------------------------|---------|
| Fetch | `fetch_reg_block_pkg.sv`: `uvm_mem instruction_memory` (RO, `2**(FINAL_ADDR_WIDTH-2)` words) | `fetch_top.InstrMem.mem` | `fetch_mem_checker_pkg.sv`: at start of test every ROM word equals the `INSTR_MEM_PATH` image |
| Decode | `decode_reg_block_pkg.sv`: `gpr_rf` (`decode_gpr_reg_pkg.sv`, 32 regs) + `fpr_rf` (`decode_fpr_reg_pkg.sv`, 32 regs) | `decode_top.DUT.RF.M1..M4.mem[i]` (4 byte lanes), `decode_top.DUT.FPRF.mem[i]` | predictor uses the mirror as its register-file model; `decode_reg_checker_pkg.sv` compares mirror vs DUT on every write-back plus a final 64-register sweep |
| CSR | `csr_reg_block_pkg.sv`: the 17 implemented CSRs, per-bit RW/RO from the `csr_defs.sv` write masks, reset values from `ResetCsrFile` | `csr_top.DUT.CsrFile[index]` | predictor updates the mirror; `csr_reg_checker_pkg.sv` compares every CSR each cycle plus a final sweep |
| Memory | `mem_reg_block_pkg.sv`: `uvm_mem data_memory` (RW) | `mem_top.DataMem.mem` | `mem_ral_checker_pkg.sv`: reset image is all zero; every AXI write beat (strobe-merged) lands in the RAM |

Caches are not RAL-modelled (tag/data arrays are not architecturally addressable). They are covered by the Fetch/Memory scoreboards (end-to-end against the flat golden model), by `Verification/Core/Memory/cache_sva.sv` (bound into `DUT.ICache` and `DUT.DCache`; it keeps an independent true-LRU reference built from observed hits and refills and checks the victim on every miss into a full set), by `Verification/Protocol/AXI_Assertions.sv`, and, for the D-cache, by the RAL check of every write-back burst into the backing RAM.

Execute, WriteBack, Hazard and FPU hold no addressable storage, so they have no RAL model. RAL HDL roots default to the stand-alone `*_top` modules. The full-core `risc_test` re-roots them with `uvm_reg_block::set_hdl_path_root()` (`risc_top.InstrMem`, `risc_top.DUT.Decode`, `risc_top.DataMem`), so the same RAL checkers run inside the full core. `risc_top` instantiates the instruction/data memory AXI slaves on the core's I/D AXI master ports.

## Python Program Generator

The random program generator is:

- [`Program/riscv_testcase_generator.py`](/home/marwan-ahmed/Work/RiscV/Program/riscv_testcase_generator.py)

It generates:

- assembly listings
- binary instruction files
- hex output
- `program_info.txt`, which the full-core UVM test uses to estimate when the program image ends

Related files:

- [`Program/README.md`](/home/marwan-ahmed/Work/RiscV/Program/README.md)
- [`Program/Dump/program_info.txt`](/home/marwan-ahmed/Work/RiscV/Program/Dump/program_info.txt)
- [`Program/Dump/assembly1.s`](/home/marwan-ahmed/Work/RiscV/Program/Dump/assembly1.s)
- [`Program/Dump/binary1.txt`](/home/marwan-ahmed/Work/RiscV/Program/Dump/binary1.txt)
- [`Program/Dump/hex1.v`](/home/marwan-ahmed/Work/RiscV/Program/Dump/hex1.v)

## Important Repo-Specific Notes

- `Scratch/`, `ThirdParty/` and the generator outputs in `Program/Dump/` are generated, local-only files (see `Scripts/untrack.sh`). Do not treat them as source of truth.
- The main source of truth for architectural intent is the RTL under `Design/` plus the scoreboards under `Verification/`.
- The testbench reads its program (`binary1.txt`, `program_info.txt`) from the directory given by the `PROGRAM_DIR` parameter of `fetch_top` / `risc_top` (`-gPROGRAM_DIR=<dir>`); the do files and `regress.sh` resolve every other path from their own location. The Python generator still has hard-coded Windows default output paths (use `--out-dir`):
  - [`Program/riscv_testcase_generator.py`](/home/marwan-ahmed/Work/RiscV/Program/riscv_testcase_generator.py)
- `FINAL_ADDR_WIDTH = 10` sizes the instruction/data memories (and their RAL `uvm_mem` models) at 256 words.

## Practical Workflow

When working on this repo later, the quickest path is usually:

1. Read [`Design/Common/shared_pkg.sv`](/home/marwan-ahmed/Work/RiscV/Design/Common/shared_pkg.sv).
2. Read the relevant stage RTL in `Design/`.
3. Read the matching scoreboard in `Verification/<Block>/`.
4. If debugging full-core behavior, start from [`Verification/Core/Risc/risc_top.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/risc_top.sv) and [`Verification/Core/Risc/risc_test_pkg.sv`](/home/marwan-ahmed/Work/RiscV/Verification/Core/Risc/risc_test_pkg.sv).
5. If the failure depends on program contents, inspect the files in `Program/Dump/`.

## Suggested Next Improvements

If this repo will be used repeatedly, the highest-value cleanup items are:

- replace hard-coded absolute Windows paths with relative paths or plusargs
- separate generated artifacts from maintained source
- document memory initialization flow for instruction/data memories

