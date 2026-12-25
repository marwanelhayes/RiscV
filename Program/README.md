# RiscV32ISA Random Test cases Generator
A random instruction generator for the RISCV architecture for testing purposes

The script receives as input the number of test cases to produce, number of instructions per test case, and number of registers to randomly choose from.

Outputs three distinct files for each test case. A binary file with the instructions in binary format, a hex file with the instructions in hex format formatted in little endian, and an assembly file where the instructions are simply shown in assembly format with their corresponding memory addresses and hex value.

## Architectural certification tests (`build_act.py`)
`python3 Program/build_act.py --xlen <32|64> --out <dir>` builds the self-checking programs of riscv-arch-test for `riscv_soc`:
unprivileged, exceptions, interrupts, PMP and virtual memory. It takes the configuration of a core with the same device addresses and
sets every implementation choice to the value of this core. The Sail model computes the expected results. `<dir>/bin/<test>.bin` is a
raw image for 0x8000_0000. `Scripts/regress.sh -E` calls this script and runs the images.
