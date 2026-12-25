# Verification/Core/Rvc

Exhaustive check of `Design/Core/Pipeline/c_expander.sv`.

- Top: `rvc_top.sv` (run with `Scripts/regress.sh -t rvc_top`, or `Scripts/sim_rvc.do`). Not a UVM env: the unit is a pure function, so the sweep of all 49152 parcels with `Parcel[1:0] != 2'b11` is complete.
- Reference: `Verification/Reference/rvc_ref_pkg.sv`, written from Unpriv §27.8 (Figures 3-5, Table 39) and §28 Zca/Zcf; it returns `32'h0` for every reserved, custom or illegal encoding.
- Second reference: `Scripts/rvc_gnu_table.py` writes the expansion of every compressed parcel by the GNU assembler and disassembler; `rvc_gnu_table` compares the DUT with it. The parcel 0x6101 (C.ADDI16SP with a zero immediate) is reserved, although the GNU tools accept it.
- XLEN: `+define+XLEN` from the compile (`Scripts/compile.do`), default 32.
- Checks: DUT equals reference for every parcel (each mismatch is a `UVM_ERROR`), and every listing row that exists at the XLEN is hit at least once. A replay of all 65536 parcels in reverse and shuffled order checks that the output is known and, for compressed parcels, unchanged; no expansion may be MISC-MEM or a SYSTEM instruction other than EBREAK. Covergroups record rows, immediates and registers. Result: `RVC PASS` or `RVC FAIL` plus the UVM report summary that `regress.sh` parses.
