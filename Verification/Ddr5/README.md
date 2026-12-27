# Verification/Ddr5

Test bench of the DDR5 controller `ddr5_ctrl`.

| Top | Content |
|---|---|
| `ddr5_top` | the controller (`BENCH_MODEL=0`) or the behavioural bench model (`BENCH_MODEL=1`), PHY and device models, AXI, APB and clock agents, passive port agent, scoreboard, assertions |
| `ddr5_trace_top` | no controller: plays one trace (`+TRACE=<name> +KIND=clean\|bad`) into the same checkers |

- `ddr5_top` plusargs: `+DDR5_TEST=<sequence class>`, `+CLOCKS=<AXI>_<controller>_<APB>` in MHz (default `400_400_100`), `+DDR5_FAULT=<name>` (bench model only). Parameter `ID_WIDTH`.
- Run: `Scripts/regress.sh -t ddr5_top` (see `Scripts/README.md`), or `Scripts/sim_ddr5.do`.
- Memory model: one byte for each address, from the AXI burst pseudocode. It never reads the device model.
- Scoreboard: every response, ID, read beat and register transfer; every command against the request queue order, the write block rules and the programmed times.
- The bench model proves the bench, not the controller. It is never a reference for the design.
- The top can stop all clocks, invert the inputs of the AXI or APB port between two clock edges, and show the traffic of another APB peripheral. With inverted inputs it checks that no output of that port changes between two edges. The AXI response payload is checked in every test, also while its VALID is low.

## Coverage

`ddr5_subscriber` samples the monitors, the pins and the request and response queue observations. The smallest distances that the design
reaches are named constants in `ddr5_subscriber_pkg.sv`: `TURN_ACT_ACT`, `TURN_RD_RD`, `TURN_RD_WR`, `TURN_WR_WR`, `GAP_BANK_OVER`, `DLLK_SLACK`.

Reasons of the `ignore_bins`:

| Cross | Excluded | Reason |
|---|---|---|
| `Burst_cg` burst x aligned x size | unaligned WRAP; unaligned size 0; burst type 11 and sizes above the data width | an unaligned WRAP is not legal; one byte is always aligned; refused forms have no address sequence |
| `Resp_cg` cause x size | size cause with a legal size; served or not ready with a size above the data width | a size above the data width is always the cause of the refusal |
| `Len_cg` shape | FIXED above 16 beats; WRAP of 1 or more than 16 beats | not legal in AXI4 |
| `Resp_cg` cause x phase | served before Ready; refused as not ready after Ready | an address accepted before Ready is refused, one accepted after it is not |
| `Block_cg` blocks x burst | FIXED with more than one block; WRAP with more than two blocks at a data width of 32 | a FIXED burst keeps one address; 16 beats of 4 bytes span at most two blocks |
| `Hazard_cg` pair x ID x distance | two reads or two writes overlapped | the port has one read and one write in progress at most |
| `Handshake_cg` beat position | AW, B, AR | those channels have no beats |
| `ApbState_cg` | idle to access, setup not to access, access to access | APB phase order; PREADY is always high |
| `ApbState_cg` idle x direction | idle | an idle bus has no transfer |
| `Size_cg` lane crosses | WRAP from a lane that is not a multiple of the size | an unaligned WRAP is not legal |
| `Id_cg` ID x width | one bit set or other value with an ID width of 1 | a one bit ID is zero or all ones |
| `Resp_cg` not ready x state | the other causes; the operating state | the cross is for the refusal before Ready only |
| `Pslverr_cg` | locked and STATUS on a read | those reads are permitted |
| `Cmd_cg` | ACT, READ or WRITE after MRW or MPC; MRW or MPC after traffic; MPC after MRW; REFab after MPC | fixed initialization order |
| `Cmd_cg` | READ or WRITE after REFab; REFab after ACT | a refresh needs idle banks, and an open request ends first |
| `Mrw_cg`, `Mpc_cg` next command | every successor except the one of the sequence | fixed initialization order |
| `PhyDelay_cg`, `Reset_cg` | zero reads in progress with a delay or an answer phase | a read in progress holds a credit |
