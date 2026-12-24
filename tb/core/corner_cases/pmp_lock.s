# A locked PMP region cannot be changed. If it starts at the address of the region
# before it (TOR), that address cannot be changed either.

  la    t0, trap_handler
  csrw  mtvec, t0
  li    t1, 0x08000010              # 0x20000040
  csrw  pmpaddr0, t1
  li    t2, 0x08000020              # 0x20000080
  csrw  pmpaddr1, t2
  li    t3, 0x08000040
  csrw  pmpaddr2, t3
  li    t4, 0x00008900              # region 1: locked, TOR, read only
  csrw  pmpcfg0, t4

  csrw  pmpaddr0, x0                # must not change: start of the locked region
  csrw  pmpaddr1, x0                # must not change: locked
  csrw  pmpaddr2, x0                # may change
  csrw  pmpcfg0, x0                 # region 1 must stay
  li    t4, 0x1F001F1F
  csrw  pmpcfg0, t4                 # regions 0, 2 and 3 change, region 1 stays
  csrr  a0, pmpaddr0
  csrr  a1, pmpaddr1
  csrr  a2, pmpaddr2
  csrr  a3, pmpcfg0
  csrw  pmpcfg0, x0

# The locked region also holds for machine mode
  la    s2, DTCM
  lw    a4, 0x40(s2)                # may be read
  sw    a4, 0x40(s2)                # may not be written: traps
  sw    a4, 0x3E(s2)                # the second half is in the region: traps
  sw    a4, 0x7E(s2)                # the first half is: traps
  sw    a4, 0x3C(s2)                # just before: works
  sw    a4, 0x80(s2)                # just behind: works
  amoadd.w a5, a4, (s2)
  addi  s3, s2, 0x44
  amoadd.w a5, a4, (s3)             # needs read and write: traps
  lr.w  a6, (s3)                    # only reads: works
  sc.w  a7, a4, (s3)                # traps
done:
  j     done

.align 6
trap_handler:
  csrr  s0, mepc
  addi  s0, s0, 4
  csrw  mepc, s0
  addi  s1, s1, 1                   # counts the traps: 5
  mret

.org DTCM + 0x40
  .word 0x33333333, 0x44444444
