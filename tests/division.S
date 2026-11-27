.text
.global div_results
# Four back-to-back operations with different destinations and signedness.
div_results:
    div t0, a0, a1
    rem t1, a0, a1
    divu t2, a0, a1
    remu t3, a0, a1
    sw t0, 0(a2)
    sw t1, 4(a2)
    sw t2, 8(a2)
    sw t3, 12(a2)
    ret

.global load_div_results
# Loads feed both operands; store stalls overlap the next operation.
load_div_results:
    lw t0, 0(a0)
    lw t1, 4(a0)
    div t2, t0, t1
    sw t2, 0(a1)
    rem t2, t0, t1
    sw t2, 4(a1)
    divu t2, t0, t1
    sw t2, 8(a1)
    remu t2, t0, t1
    sw t2, 12(a1)
    ret

.global dependent_div
# Result forwarding directly between two divide operations.
dependent_div:
    divu t0, a0, a1
    divu a0, t0, a2
    ret
