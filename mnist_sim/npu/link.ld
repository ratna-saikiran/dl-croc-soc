OUTPUT_ARCH("riscv")
ENTRY(_start)
MEMORY { ITCM (rx) : ORIGIN = 0x00000000, LENGTH = 4K
         DTCM (rw) : ORIGIN = 0x00100000, LENGTH = 7936 }
SECTIONS {
  .text  : { *(.text._start) *(.text*) } > ITCM
  .image (NOLOAD) : { *(.image) } > DTCM
  .data : ALIGN(4) { _data_start = .; *(.data*) *(.sdata*) *(.rodata*) *(.srodata*) . = ALIGN(4); } > DTCM
  .bss (NOLOAD) : ALIGN(4) { *(.sbss*) *(.bss*) *(COMMON) _bss_end = .; } > DTCM
  /DISCARD/ : { *(.riscv.attributes) *(.comment) }
}
ASSERT(0x101F00 - _bss_end >= 256, "less than 256 bytes of stack left in DTCM")
