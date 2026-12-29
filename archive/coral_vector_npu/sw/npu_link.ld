OUTPUT_ARCH("riscv")
ENTRY(_start)
MEMORY { ITCM (rx) : ORIGIN = 0x00000000, LENGTH = 8K
         DTCM (rw) : ORIGIN = 0x00100000, LENGTH = 7936 }
SECTIONS {
  .text : { *(.text._start) *(.text*) *(.rodata*) *(.srodata*) } > ITCM
  .bss (NOLOAD) : { *(.sbss*) *(.bss*) *(COMMON) } > DTCM
  /DISCARD/ : { *(.data*) *(.sdata*) *(.riscv.attributes) *(.comment) }
}
