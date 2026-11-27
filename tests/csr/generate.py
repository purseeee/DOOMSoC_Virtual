"""Generate a self-checking RV32IM_Zicsr program and independent expectations."""
from pathlib import Path
import random
out = ['.option norelax', '.section .init,"ax"', '.global _start', '_start:',
       'li sp, 0x10010000', 'li s0, 0x10000000', 'li s1, 0',
       'la t0, trap_handler', 'csrw mtvec, t0', 'csrw mscratch, zero']
checks = 0
def emit(*lines): out.extend(lines)
def check(reg, value):
 global checks
 checks += 1
 emit(f'li s1, {checks}', f'li t6, 0x{value & 0xffffffff:08x}', f'bne {reg}, t6, fail')
def raw(f3, rd, rs1, csr=0x340):
 emit(f'.word 0x{((csr<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|0x73):08x}')
# All six forms, all immediates, rd=rs1, rd=x0, x0 vs a register containing zero.
rng = random.Random(0xC5A)
state = 0
for i in range(240):
 f3 = [1,2,3,5,6,7][i % 6]
 z = (i // 6) % 32
 value = (rng.getrandbits(32) if i%5 else 0) if f3<4 else z
 rs1 = (0 if i%11==0 else 5) if f3<4 else z
 if f3<4:
  emit(f'li t0, 0x{value:08x}')
  if rs1==0: value=0
 else:
  # Producer with rd matching zimm must never forward over the literal.
  if z: emit(f'li x{z}, 0x5a5a') if z not in [2,8,9,26,27] else None
 rd = 0 if i%13==0 else (5 if i%7==0 else 6)
 # Avoid corrupting program infrastructure from the deliberate zimm producer.
 emit('li s0, 0x10000000', 'li sp, 0x10010000')
 old=state
 raw(f3,rd,rs1)
 if f3 in [1,5]: state=value
 elif rs1:
  state = state|value if f3 in [2,6] else state & ~value
 state &= 0xffffffff
 if rd: check(f'x{rd}',old)
 emit('csrr t1, mscratch');check('t1',state)
# Dependent CSR result consumed immediately by ALU/store/branch.
emit('li t0, 99', 'csrrw t1, mscratch, t0', 'addi t2, t1, 3');check('t2', state+3)
emit('csrr t1, mscratch', 'sw t1, 0(s0)', 'lw t2, 0(s0)', 'csrw mscratch, t2', 'csrr t3, mscratch');check('t3',99)
# Older multicycle instructions and younger stores must coexist with CSR serialization.
emit('li t0, 1234', 'li t1, 7', 'div t2, t0, t1', 'csrw mscratch, t2', 'csrr t3, mscratch');check('t3',176)
emit('mul t2, t3, t1', 'sw t2, 4(s0)', 'csrr t4, mscratch', 'lw t3, 4(s0)');check('t3',1232)
# Wrong-path CSR must be flushed.
emit('beq zero, zero, 1f', 'csrwi mscratch, 31', '1:', 'csrr t1, mscratch');check('t1',176)
emit('jal ra, 2f', 'csrwi mscratch, 30', '2:', 'csrr t1, mscratch');check('t1',176)
# WARL and read-only registers.
emit('csrr t1, misa');check('t1',0x40001100)
emit('csrw misa, zero', 'csrr t1, misa');check('t1',0x40001100)
emit('li t0, -1', 'csrw mstatus, t0', 'csrr t1, mstatus');check('t1',0x1888)
emit('csrw mie, t0', 'csrr t1, mie');check('t1',0)
emit('csrw mepc, t0', 'csrr t1, mepc');check('t1',0xfffffffc)
for f in [2,3,6,7]:
 raw(f,6,0,0xf11);check('t1',0)
# Counter half writes, inhibition, aliases and carry.
emit('csrwi mcountinhibit, 5', 'li t0, 0x12345678', 'csrw mcycleh,t0',
     'li t0, 0xfffffff0', 'csrw mcycle,t0', 'csrr t1,cycle');check('t1',0xfffffff0)
emit('csrr t1,cycleh');check('t1',0x12345678)
emit('li t0, 0xabc', 'csrw minstreth,t0', 'li t0, 99', 'csrw minstret,t0', 'csrr t1,instret');check('t1',99)
emit('csrr t1,instreth');check('t1',0xabc)
emit('csrwi mcycleh,0', 'li t0,-2', 'csrw mcycle,t0', 'csrci mcountinhibit,1',
     'nop', 'nop', 'csrsi mcountinhibit,1', 'csrr t1,mcycleh');check('t1',1)
# A minstret write must suppress retirement of that same instruction.
emit('csrwi minstreth,0', 'csrci mcountinhibit,4', 'csrwi minstret,0',
     'addi t0,zero,1', 'addi t0,t0,1', 'csrr t1,minstret');check('t1',2)
# Pause retirement, then count an exact branch/load/store/M sequence.
emit('csrsi mcountinhibit,4', 'csrwi minstret,0', 'csrci mcountinhibit,4',
     'sw t0,8(s0)', 'lw t1,8(s0)', 'mul t2,t0,t1', 'div t3,t2,t0',
     'beq t0,t1,3f', 'addi t0,zero,0', '3:', 'csrr t1,minstret')
# The instruction clearing IR completes under the previous inhibited state.
check('t1',5)
# Illegal accesses: handler checks mcause/mepc/mtval, then skips the fault.
emit('li s10,0', 'la t0,trap_handler', 'csrw mtvec,t0')
invalid = [(1,6,0,0xf11), (2,6,5,0xf11), (3,6,5,0xf11),
           (5,0,0,0xf11), (6,6,1,0xf11), (7,6,1,0xf11),
           (2,6,0,0x777), (1,0,0,0x777), (4,6,0,0x340), (0,6,0,0)]
for index,(f,rd,rs,addr) in enumerate(invalid):
 word=(addr<<20)|(rs<<15)|(f<<12)|(rd<<7)|0x73
 emit('li t0,0', 'li t1,0x55aa', f'la s11,fault{index}', f'li s9,0x{word:08x}',f'fault{index}:', f'.word 0x{word:08x}')
 check('t1',0x55aa)
check('s10',len(invalid))
emit('li a0,0', 'j finish', 'trap_handler:', 'csrr t4,mcause', 'li t5,2', 'bne t4,t5,trap_fail',
     'csrr t4,mepc','bne t4,s11,trap_fail','csrr t4,mtval','bne t4,s9,trap_fail',
     'addi s10,s10,1','addi t4,s11,4','jalr zero,t4,0', 'trap_fail:', 'li s1,0xeeee',
     'fail:', 'mv a0,s1', 'finish:', 'li t0,0x30000014', 'sw a0,0(t0)', '4: j 4b')
Path('tests/build/csr/program.S').write_text('\n'.join(out)+'\n')
print(f'Generated {checks} self-checks, 240 mixed CSR operations, 10 illegal-access traps')
