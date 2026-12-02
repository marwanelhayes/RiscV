# Design/Common

Shared package and the generic multiplexers.

- `shared_pkg.sv`: types, enums, parameters (XLEN-dependent widths, cache, TLB, PMP) used by every other file. Compiled first.
- `risc_mux2.sv`, `risc_mux3.sv`, `risc_mux4.sv`: parameterised muxes (forwarding, write-back select).
- Spec: `Documentation/Spec/linux/ISA_RV_BASE.md`, `PRIV_ARCH.md`.
- Verified indirectly by every environment; `Verification/Core/Execute/` (`execute_top`) exercises the forwarding muxes.
Source order: `files.f` (read with `-F`).
