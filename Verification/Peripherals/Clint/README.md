# Verification/Peripherals/Clint

UVM environment for `Design/Peripherals/clint.sv` (ACLINT MSWI + MTIMER behind an APB4 slave port).

- Top: `clint_top.sv` (run with `Scripts/regress.sh -t clint_top`); the bench drives rtc_i at clock ratios 4, 5 and 100. Packages follow the house layout (item, driver, monitor, seq, agent, scoreboard, subscriber, predictor, env, test).
- Driver = APB master (setup and access phases); monitor = one item per clock; predictor from the ACLINT spec, compared every clock (MTime, MTimerIrq, MSoftIrq, PRData of a read access).
- RAL: `clint_reg_block_pkg.sv`, frontdoor through `Verification/Protocol/apb_reg_adapter_pkg.sv`; the test runs `uvm_reg_hw_reset_seq`, `uvm_reg_access_seq`, `uvm_reg_bit_bash_seq` (mtime excluded from bit-bash and reset compare).
- Checks: scoreboard plus `clint_sva.sv` (irq compare, mtime step and RTC latency, byte strobes, unmapped offsets).
- Source order: `files.f` (read with `-F`).
