OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
 .rom_origin 0 : { BYTE(0) }
 .text 0x54844 : { *(.init) *(.text*) *(.rodata*) }
}
