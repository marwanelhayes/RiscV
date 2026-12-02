# Design/Core

Processor top and the units it instantiates.

- `riscv_processor.sv`: connects the five stages, hazard unit, CSR file, MMU, caches and FPU; AXI master ports for I and D.
- `Pipeline/`, `Csr/`, `Mmu/`, `Cache/`, `Fpu/`: one folder per functional unit.
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md`, `PRIV_ARCH.md`; `Documentation/Notes/blocks/B7.md` for the bus plan.
- Verified by `Verification/Core/Risc/` (`risc_top`: ISS and Spike lock-step, riscv-tests compliance).
Source order: `files.f` (read with `-F`).
