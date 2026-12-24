# MPRV: machine mode checks its loads as if it were user mode. MRET to user mode must
# switch that off again, or the next trap handler would get user rights.

  la    t0, trap_handler
  csrw  mtvec, t0
  la    a0, DTCM
  li    t1, 0x21800
  csrc  mstatus, t1                 # MPP = user mode, MPRV off
  lw    a1, 0(a0)                   # machine rights: works
  li    t1, 0x20000
  csrs  mstatus, t1                 # MPRV on
  lw    a2, 0(a0)                   # user rights, and no region is open: traps
  sw    a2, 4(a0)                   # traps too
  li    t1, 0x21800
  csrc  mstatus, t1                 # the trap has set MPP to machine mode

# Open everything for user mode, go there with MPRV on, and come back
  li    t2, -1
  csrw  pmpaddr0, t2
  li    t2, 0x1F
  csrw  pmpcfg0, t2
  li    t1, 0x20000
  csrs  mstatus, t1
  lw    a5, 4(a0)                   # user rights again, and now it is open
  la    t0, user
  csrw  mepc, t0
  mret                              # MPRV must be 0 after this
user:
  lw    a3, 0(a0)
  ecall                             # back to machine mode, see below
back:
  csrw  pmpcfg0, x0                 # nothing is open for user mode any more
  li    t1, 0x1800
  csrc  mstatus, t1                 # MPP = user mode
  lw    a4, 0(a0)                   # machine rights: works
done:
  j     done

.align 6
trap_handler:
  csrr  s0, mcause
  andi  s0, s0, 0xF
  li    s1, 8                       # ECALL from user mode
  beq   s0, s1, from_user
  csrr  s0, mepc
  addi  s0, s0, 4
  csrw  mepc, s0
  mret
from_user:
  la    s0, back
  jr    s0                          # stay in machine mode

.org DTCM
  .word 0x11111111, 0x22222222
