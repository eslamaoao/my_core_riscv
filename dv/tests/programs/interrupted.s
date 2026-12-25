# An interrupt comes just when a certain instruction is in EX. This instruction must be thrown
# away and run again after the handler, and it may not do anything twice. The clock cycles were
# found with the page: the line goes up two cycles before the instruction is in EX.
#
# irq 16 at 16      (fence)
# irq 16 at 35      (fence_i)
# irq 16 at 56      (env_call)
# irq 16 at 96      (break_point)
# irq 16 at 136     (multiply)
# irq 16 at 155     (divide)
# irq 16 at 206     (csr)
# irq 16 at 225     (branch)
# irq 16 at 246     (atomic)
# irq 16 at 266     (store)
# irq 16 at 288     (load)
# irq 16 at 308     (root)

.clic 16, 10, 1

  la    t0, table
  csrw  mtvt, t0
  la    s0, DTCM + 0x80
  li    s1, 0x40490FDB               # pi
  li    a0, 7
  csrsi mstatus, 8
  nop
  nop
fence:
  fence
  nop
  nop
  nop
  nop
fence_i:
  fence.i
  nop
  nop
  nop
  nop
env_call:
  ecall
  nop
  nop
  nop
  nop
break_point:
  ebreak
  nop
  nop
  nop
  nop
multiply:
  mul   a1, a0, a0
  nop
  nop
  nop
  nop
divide:
  div   a2, a0, a1
  nop
  nop
  nop
  nop
csr:
  csrrw a3, mscratch, a0
  nop
  nop
  nop
  nop
branch:
  bne   a0, x0, after_branch
  nop
after_branch:
  nop
  nop
  nop
  nop
atomic:
  amoadd.w a4, a0, (s0)
  nop
  nop
  nop
  nop
store:
  sw    a0, 5(s0)
  nop
  nop
  nop
  nop
load:
  lw    a5, 5(s0)
  nop
  nop
  nop
  nop
root:
  fsqrt.s a6, s1, rne
  nop
  nop
done:
  j     done

.align 6
handler:                             # counts how often it was here
  addi  s2, s2, 1
  mret

.align 6
trap_handler:                        # ECALL and EBREAK: go on behind them
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  addi  s3, s3, 1
  mret

.align 6
table:
  .space 64
  .word handler
