# Verification/Peripherals/Clint

UVM environment for `Design/Peripherals/clint.sv` (ACLINT MSWI + MTIMER behind an APB4 slave port).

- Top: `clint_top.sv` (run with `Scripts/regress.sh -t clint_top`); `TIMEBASE_DIV = 3` so the tick divider is exercised. Packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Driver = APB master (setup and access phases); monitor = one item per clock; predictor from the ACLINT spec and the card, compared every clock (MTime, MTimerIrq, MSoftIrq, PRData of a read access).
- RAL: `clint_reg_block_pkg.sv`, frontdoor through `Verification/Protocol/apb_reg_adapter_pkg.sv`; the test runs `uvm_reg_hw_reset_seq`, `uvm_reg_access_seq`, `uvm_reg_bit_bash_seq` (mtime excluded from bit-bash and reset compare by the card).
- Checks: scoreboard plus `clint_sva.sv` (irq compare, mtime step and divider, byte strobes, unmapped offsets).
- Spec: `Documentation/Spec/linux/modules/CLINT.md`; card `Documentation/Notes/blocks/B7.md`; coverage: `Verification/COVERAGE_README.md`.
- Source order: `files.f` (read with `-F`).
