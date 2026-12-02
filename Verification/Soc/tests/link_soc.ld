/* =============================================================================
 * link_soc.ld
 * -----------------------------------------------------------------------------
 * Link script for the SoC directed tests (soc_top, QEMU virt map). The boot
 * ROM at 0x1000 jumps to 0x8000_0000 (DRAM_BASE, 64 MiB): _start must be the
 * first word of .text.init there. Code and data are contiguous; .bss is not in
 * the image (every model reads absent DRAM as 0).
 * ===========================================================================*/
OUTPUT_ARCH( "riscv" )
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text : { *(.text) }
  .rodata : { *(.rodata) *(.rodata.*) }
  .data : { *(.data) *(.sdata) }
  .bss : { *(.bss) *(.sbss) }
  _end = .;
  ASSERT(_end <= 0x84000000, "image does not fit in the 64 MiB DRAM")
}
