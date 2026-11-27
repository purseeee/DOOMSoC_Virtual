.section .init
.globl _start
_start:
    li t0, 0x30000004
    lw t1, 0(t0)
    li t3, 3
1:
    lw t2, 0(t0)
    sub t2, t2, t1
    bltu t2, t3, 1b
    li t0, 0x30000014
    sw zero, 0(t0)
2:
    j 2b
