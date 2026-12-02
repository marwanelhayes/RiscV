# Design/Core/Cache

L1 cache and atomic-operation unit.

- `cache.sv`: configurable L1 (instruction and data instances), write-back with AXI refill.
- `amo_unit.sv`: LR/SC and AMO read-modify-write.
- Spec: `Documentation/Spec/linux/ISA_A.md`, `modules/AMO_UNIT.md`, `modules/CACHE_MAINTENANCE.md`; Documentation/Spec/caches.pdf.
- Verified by `Verification/Core/Memory/` (`mem_top`, `cache_sva.sv`) and `Verification/Core/Risc/`.
Source order: `files.f` (read with `-F`).
