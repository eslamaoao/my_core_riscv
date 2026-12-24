# User mode can never block an interrupt. Everything that would stop one in machine mode is
# set here: MIE is 0, the threshold is the highest, and level 200 is still active. The
# interrupt has only level 10, and it must be taken anyway.

# irq 16 at 60
# irq 16 at 85
# irq 16 at 111

.clic 16, 10, 1

  la    t0, table
  csrw  mtvt, t0
  li    t0, -1                      # user mode may use everything
  csrw  pmpaddr0, t0
  li    t0, 0x1F
  csrw  pmpcfg0, t0

  csrci mstatus, 8                  # MIE = 0
  li    t0, 255
  csrw  mintthresh, t0
  li    t0, 0x00C80000              # as if a trap had come from user mode at level 200
  csrw  mcause, t0
  la    t0, user
  csrw  mepc, t0
  li    s0, 30
  mret
user:
  addi  s0, s0, -1
  bnez  s0, user
done:
  j     done

.align 6
handler:
  addi  s1, s1, 1                   # must be 3 at the end
  csrr  s2, mcause                  # line 16, and level 200 before it
  csrr  s3, mintstatus              # level 10 runs now
  mret                              # back to user mode, with level 200 active again

.align 6
table:
  .space 64
  .word handler
