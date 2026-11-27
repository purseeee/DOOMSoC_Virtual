OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
    ROM (rx) : ORIGIN = 0, LENGTH = 16M
    RAM (rw) : ORIGIN = 0x10000000, LENGTH = 48M
}
SECTIONS {
    .rom_origin 0 : { BYTE(0) } > ROM
    /* The tested RTL resets to this address. Keep it fixed across rebuilds. */
    .init 0x54844 : { KEEP(*(.init)) } > ROM
    .text : { *(.text*) *(.rodata*) } > ROM
    .data : ALIGN(16) {
        __data_start = .;
        *(.data*) *(.sdata*) *(.got*)
        . = ALIGN(16);

    } > RAM AT> ROM
    .tdata : ALIGN(16) { __tls_base = .; *(.tdata*) . = ALIGN(16); } > RAM AT> ROM
    __data_end = .;
    __data_load = LOADADDR(.data);
    .tbss (NOLOAD) : ALIGN(16) { __bss_start = .; *(.tbss*) } > RAM
    .bss (NOLOAD) : ALIGN(16) {
        . += SIZEOF(.tbss);
        . = ALIGN(16);

        *(.bss*) *(.sbss*) *(COMMON)
        . = ALIGN(16);
        __bss_end = .;
    } > RAM
    __heap_start = __bss_end;
    __heap_end = 0x12f00000;
    __stack_top = 0x13000000;
    ASSERT(__bss_end < __heap_end, "RAM exhausted")
}
