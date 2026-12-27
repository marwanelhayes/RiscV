# Scripts and Questa Simulation Setup

## Overview
What is verified, by which test and checker, is in [`Verification/VPLAN.md`](../Verification/VPLAN.md).

This folder contains Questa simulation scripts for the RISC-V 5-stage pipeline processor.

## Folder Structure
```
Scripts/
├── compile.do       # Compile all design and verification files (incl. RAL packages); recreates the work library
├── add_files.do     # Add files to Questa project (Scratch)
├── sim_fetch.do     # Simulate Fetch stage verification
├── sim_decode.do    # Simulate Decode stage verification
├── sim_execute.do   # Simulate Execute stage verification
├── sim_mem.do       # Simulate Memory stage verification
├── sim_writeback.do # Simulate Write-back stage verification
├── sim_fpu.do       # Simulate FPU verification
├── sim_csr.do       # Simulate CSR verification
├── sim_hazard.do    # Simulate Hazard unit verification
├── sim_tlb.do       # Simulate TLB verification
├── sim_ptw.do       # Simulate PTW verification
├── sim_pmp.do       # Simulate PMP verification
├── sim_rvc.do       # Simulate c_expander exhaustive check
├── sim_risc.do      # Simulate full processor verification
├── sim_ddr5.do      # Simulate the DDR5 controller bench with one test
├── regress.sh       # Headless regression (all tops x XLEN x seeds, compliance, merged coverage)
├── synth.sh         # Yosys synthesis (outputs in Scratch/syn/out_rv<XLEN>/)
├── rvc_gnu_table.py # Expansion of every compressed parcel by the GNU tools (rvc_top)
├── testfloat_vectors.sh # Berkeley TestFloat vectors (flp_top)
├── untrack.sh       # Untrack generated files
└── README.md        # This file
```
(Run outputs go to `<repo>/Scratch/`, not tracked.)

## Quick Start

Every script finds the repository from its own location (`[status file]` in the do files, `$0` in `regress.sh`), so they run from any directory; the work library is created in the current directory. `Scratch/` is the usual place for interactive runs.

The programs for `fetch_top` and `risc_top` are read from the directory given by their `PROGRAM_DIR` parameter (`-gPROGRAM_DIR=<dir>`, see `Verification/Common/tb_base_pkg.sv`). `sim_fetch.do` and `sim_risc.do` pass `<repo>/Program/Dump`; create the program there first with `python3 Program/riscv_testcase_generator.py --out-dir Program/Dump`. Regenerate images from older checkouts before running the full core. Its 4 KiB RAM now holds both instructions and data, and the generator places random stores above the program.

### 1. Compile All Files
```tcl
cd <repo>/Scratch
do ../Scripts/compile.do                 # XLEN 32
set XLEN 64; do ../Scripts/compile.do    # RV64 core
```

### 2. Add Files to Project (Scratch Area)
To add files to a new Questa project (creates files in the scratch area):
```tcl
cd <repo>/Scratch
do ../Scripts/add_files.do
```
This adds all design and verification files to the Questa project for the scratch area where the Questasim project will be created.

### 3. Run Individual Simulations
Each `sim_*.do` recompiles, loads its `*_top`, adds waves, and runs to completion:

| Environment | Command |
|-------------|---------|
| Fetch stage | `do ../Scripts/sim_fetch.do` |
| Decode stage | `do ../Scripts/sim_decode.do` |
| Execute stage | `do ../Scripts/sim_execute.do` |
| Memory stage | `do ../Scripts/sim_mem.do` |
| Write-back stage | `do ../Scripts/sim_writeback.do` |
| FPU | `do ../Scripts/sim_fpu.do` |
| CSR | `do ../Scripts/sim_csr.do` |
| Hazard unit | `do ../Scripts/sim_hazard.do` |
| TLB | `do ../Scripts/sim_tlb.do` |
| PTW | `do ../Scripts/sim_ptw.do` |
| PMP | `do ../Scripts/sim_pmp.do` |
| Full processor | `do ../Scripts/sim_risc.do` |

Batch (no GUI), e.g.:
```sh
vsim -c -64 -voptargs=+acc mem_top +UVM_VERBOSITY=UVM_LOW -do "run -all; quit -f"
```

Regression (all tops × XLEN 32/64 × random seeds, one PASS/FAIL table, works in a scratch dir outside the repo):
```sh
Scripts/regress.sh                          # 3 random seeds, XLEN 32 and 64, all sixteen tops
Scripts/regress.sh -n 10                    # 10 random seeds
Scripts/regress.sh -x 64 -s 1234 -t mem_top # reproduce one failing row
Scripts/regress.sh -c                       # also run the riscv-tests compliance suite on risc_top
Scripts/regress.sh -t "" -c                 # compliance suite only
Scripts/regress.sh -t "" -f                 # upstream and directed FENCE.I tests only
Scripts/regress.sh -t "" -S                 # SoC suite only (soc_top, Verification/Soc/tests)
Scripts/regress.sh -t "" -E                 # architectural certification tests on soc_top
ACT_ONLY='M-*' Scripts/regress.sh -t "" -E  # only the programs that match the glob
SOC_ONLY=soc_traffic SOC_SEED='1 2' Scripts/regress.sh -t "" -S -P "1 7"   # one SoC program, two seeds, two PCLK_DIV values
Scripts/regress.sh -K "10:37 37:10"          # bus_top once per ACLK:PCLK period pair (ns)
Scripts/regress.sh -A "30 95"               # risc_top also with 30 % and 95 % AXI stalls
Scripts/regress.sh -c -S -C                 # also collect code coverage of the Design modules (slower)
Scripts/regress.sh -V run.log               # verdict of an existing transcript
JOBS=4 Scripts/regress.sh                   # fewer parallel simulations (default 12, ~250 MB RAM each)
```

**DDR5 controller bench:** `ddr5_top` is not in the default tops, because it elaborates only with the controller RTL or with the bench model.
```sh
Scripts/regress.sh -t ddr5_top                                   # every DDR5 test on the controller
DDR5_MODEL=1 DDR5_TESTS=axi_rand_vseq DDR5_CLOCKS="100_400_50 533_400_133" Scripts/regress.sh -t ddr5_top
DDR5_ID_WIDTH=1 Scripts/regress.sh -t ddr5_top                   # ID width 1, rows end in .id1
DDR5_MODEL=1 DDR5_FAULTS="apb_lock_missing:apb_lock_vseq" Scripts/regress.sh -x 64 -t ddr5_top
```
With `DDR5_FAULTS` only the listed runs start, a FAIL row is the expected result, and `FAIL_FAST` has no effect.

**Merged coverage:** after the runs of each XLEN, all UCDBs are merged with `vcover merge` into `Scratch/x<xlen>/merged.ucdb`, and the end of the regression prints one coverage line per covergroup type (also in `Scratch/x<xlen>/coverage.txt`). Open the merged database with `vsim -viewcov Scratch/x32/merged.ucdb` or report it with `vcover report -details`.

**External references** (`ThirdParty/`, not tracked; `THIRD_PARTY=<dir>` selects another folder):

| Row | Reference | Without the tools |
|---|---|---|
| `rvc_top` | `rvc_gnu_table.py`: the Buildroot GNU assembler and disassembler expand every compressed parcel | the regression stops |
| `flp_top` | `testfloat_vectors.sh`: Berkeley TestFloat 3 and SoftFloat 3 with the RISC-V specialization | the vectors are skipped, `flp_testfloat` does not print |
| `-E` | `Program/build_act.py`: riscv-arch-test 4 with the results of the Sail model | the row `act build` fails |

`-E` runs each certification program on `soc_top` with the instruction-set simulator and Spike in lock-step. A program checks its own
results and ends through the finisher. A failed program prints the reason on the UART: `run/jobs/act-<name>/uart.log`.

**Compliance (`-c`):** `Verification/Program/build_tests.py` builds the riscv-tests rv<XLEN>ui/um/ua/uf/mi/si `-p-` programs (unmodified sources, a link script for the core's 128 KiB address space) and, at XLEN 32 only, the rv32ui/um/ua `-v-` (Sv32 virtual-memory) programs from a build-time copy of `env/` with `DRAM_BASE = 0` (`link_v.ld`, `tohost.txt` = kernel VA `0xFFC00000 + tohost`) and each one runs on `risc_top` with `+UVM_TESTNAME=risc_compliance_test`. A test passes when it writes `tohost = 1` and the ISS lock-step reports no mismatch. Needs `riscv64-unknown-elf-gcc` and the riscv-tests sources in `third_party/riscv-tests` (`git clone --recursive https://github.com/riscv-software-src/riscv-tests third_party/riscv-tests`). Programs that do not fit the address space are listed as SKIP.

`-c` also runs the local self-modifying-code test `rv<XLEN>ui-p-fence_i_smc`. Use `-f` to select that test and the upstream `rv<XLEN>ui-p-fence_i` for each requested XLEN.

**Spike lock-step (risc_top):** when `Verification/Reference/spike/libspike_dpi.so` exists, `regress.sh` and `sim_risc.do` load it with `+SPIKE`, and the commit checker steps Spike next to the in-house ISS on every commit (`SPIKE_CHK` messages). The directed `rv<XLEN>mi-p-priv_pmp` test runs with Spike at both widths. Build the DPI library with `cd Verification/Reference/spike && make` once Spike is installed (steps in that Makefile). The core profile Spike runs with is listed at the top of `spike_dpi.cc`.

`-voptargs=+acc` is required: the UVM RAL checkers (Fetch, Decode, CSR, Memory) read DUT storage through backdoor HDL paths.

## Simulation Flow

1. Each `sim_*.do` file:
   - Calls `compile.do` to ensure all files are compiled
   - Loads the appropriate top-level testbench
   - Adds relevant signals to the waveform viewer
   - Runs the simulation to completion (`run -all`) and saves coverage

## Waveform Signals

Each simulation do file adds specific signals to the waveform:
- **Clock and Reset**: clk, rst
- **DUT Inputs**: Stage-specific input signals
- **DUT Outputs**: Stage-specific output signals
- **Pipeline Registers**: Inter-stage pipeline values
- **Internal Signals**: Key internal signals for debugging

## Requirements

- Questa SIM (Mentor Graphics/Siemens EDA)
- UVM 1.2 (bundled with Questa; set as the default `mtiUvm` in the Questa install's modelsim.ini)
- Design source files in `Design/`, verification files in `Verification/`

## Notes

- Do files resolve paths from their own location; run them from the directory that should hold the work library
- Waveforms display top DUT signals for each verification environment
- The scratch area (`Scratch/`) is where the Questasim project and compiled libraries are stored
- Use `add_files.do` to add files to a new Questa project in the scratch area
