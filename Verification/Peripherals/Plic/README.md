# Verification/Peripherals/Plic

UVM environment for `Design/Peripherals/plic.sv` (APB4 slave, 31 sources, 2 contexts).

- Top: `plic_top.sv` (run with `Scripts/regress.sh -t plic_top`); packages follow the house layout (item, monitor, seq, scoreboard, subscriber, predictor, env, test) plus `plic_reg_block_pkg.sv` (RAL).
- Stimulus: `plic_vseq` and `plic_directed_vseq` on the shared APB, interrupt and clock agents. Monitor: one sample per clock. Predictor: PLIC spec model (gateway, claim, complete, EIP), checked cycle by cycle.
- RAL: frontdoor through `Verification/Protocol/apb_reg_adapter_pkg.sv`; `uvm_reg_hw_reset_seq`, `uvm_reg_bit_bash_seq`, `uvm_reg_access_seq`. Pending and claim/complete are excluded.
- SVA in `plic_sva.sv`, bound inside the DUT.
- Coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
