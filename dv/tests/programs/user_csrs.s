# User mode and the CSRs. Which counters it may read is in mcounteren: nothing at first, then
# cycle, then instret, then both. Everything of machine mode is an illegal instruction.

  li    t0, -1                       # user mode may use the whole memory
  csrw  pmpaddr7, t0
  li    t0, 0x1F000000
  csrw  pmpcfg1, t0
  csrw  mcounteren, x0
  li    s1, 0x0541                   # the next values of mcounteren
  la    t0, user
  csrw  mepc, t0
  csrw  mstatus, x0
  mret

user:
  li    s0, 4
again:
  csrr  a0, cycle
  csrr  a1, instret
  csrr  a2, cycleh
  csrr  a3, instreth
  ecall                              # machine mode opens the next counter
  addi  s0, s0, -1
  bnez  s0, again

  csrwi frm, 1                       # the float CSRs belong to user mode
  csrr  a4, fcsr
  csrr  a5, mstatus                  # all of these trap
  csrw  mscratch, a0
  csrr  a5, mhartid
  csrrwi x0, mintthresh, 1
  csrr  a5, mnxti
  mret
done:
  j     done

.align 6
trap_handler:                        # go on behind the instruction. ECALL also changes mcounteren
  csrr  t1, mcause
  slli  t1, t1, 20
  srli  t1, t1, 20
  addi  t1, t1, -8
  bnez  t1, go_on
  andi  t2, s1, 7
  csrw  mcounteren, t2
  srli  s1, s1, 4
go_on:
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  mret
