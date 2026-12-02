/* =============================================================================
 * link.ld
 * -----------------------------------------------------------------------------
 * Link script for riscv-tests programs run on risc_top.
 *
 * The full-core bench has one 128 KiB RAM starting at address 0
 * (FINAL_ADDR_WIDTH = 17 in Design/Common/shared_pkg.sv). Its layout is
 *   0x00000 - 0x07FFF : code (.text.init, .text)
 *   0x08000 - 0x1FFFF : tohost, data, bss
 * A program whose code or data does not fit fails to link and is skipped.
 * ===========================================================================*/
OUTPUT_ARCH( "riscv" )
ENTRY(_start)

SECTIONS
{
  . = 0x000;
  .text.init : { *(.text.init) }
  .text : { *(.text) }
  ASSERT(. <= 0x8000, "code does not fit below 0x8000")
  . = 0x8000;
  .tohost : { *(.tohost) }
  .data : { *(.data) *(.sdata) }
  .bss : { *(.bss) *(.sbss) }
  _end = .;
  ASSERT(_end <= 0x20000, "data does not fit in the 128 KiB data memory")
}
