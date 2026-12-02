/* =============================================================================
 * link_v.ld
 * -----------------------------------------------------------------------------
 * Link script for the riscv-tests -v (virtual memory) programs on risc_top:
 * env/v/link.ld with the base moved from 0x80000000 to 0.
 *
 * The full-core bench has one 128 KiB RAM at address 0 (FINAL_ADDR_WIDTH = 17).
 * ===========================================================================*/
OUTPUT_ARCH( "riscv" )
ENTRY(_start)

SECTIONS
{
  . = 0x0;
  .text.init : { *(.text.init) }
  . = ALIGN(0x1000);
  .tohost : { *(.tohost) }
  . = ALIGN(0x1000);
  .text : { *(.text) }
  . = ALIGN(0x1000);
  .data : { *(.data) }
  .bss : { *(.bss) }
  _end = .;
  ASSERT(_end <= 0x20000, "data does not fit in the 128 KiB data memory")
}
