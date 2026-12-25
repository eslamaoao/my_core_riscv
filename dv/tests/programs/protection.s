# Locked regions hold for machine mode too: for loads, stores and also for the fetch. And
# every kind of region is used once, open for user mode and locked.

  la    s0, DTCM
  li    s1, 77

# Region 0: 4 bytes at DTCM + 0x40, locked, read only
  li    t0, 0x08000010
  csrw  pmpaddr0, t0
# Region 1: 64 bytes from DTCM + 0x80, locked, no rights at all
  li    t0, 0x08000027
  csrw  pmpaddr1, t0
# Region 2 and 3: from ITCM + 0x1000 to ITCM + 0x2000, locked, may be read but not executed
  li    t0, 0x04000400
  csrw  pmpaddr2, t0
  li    t0, 0x04000800
  csrw  pmpaddr3, t0
  li    t0, 0x89009891
  csrw  pmpcfg0, t0

  lw    a0, 0x40(s0)                 # may be read
  sw    s1, 0x40(s0)                 # traps
  sw    s1, 0x3E(s0)                 # the second word traps
  lw    a0, 0x80(s0)                 # traps
  lw    a0, 0x7F(s0)                 # the second word traps
  sb    s1, 0xBF(s0)                 # traps, the last byte of the region
  sb    s1, 0xC0(s0)                 # works
  lw    a0, 0x7C(s0)                 # works

  la    t1, ITCM + 0x1000
  lw    a0, 0(t1)                    # may be read
  la    s2, back_1
  jalr  x0, 0(t1)                    # the fetch traps
back_1:

# Regions 4 to 7 for user mode: 4 bytes, a range, 2^n bytes, and everything
  li    t0, 0x08000040
  csrw  pmpaddr4, t0
  li    t0, 0x08000050
  csrw  pmpaddr5, t0
  li    t0, 0x0C00001F
  csrw  pmpaddr6, t0
  li    t0, -1
  csrw  pmpaddr7, t0
  li    t0, 0x1F190812
  csrw  pmpcfg1, t0
  la    t0, user
  csrw  mepc, t0
  csrw  mstatus, x0
  mret

user:
  la    s3, SRAM
  sw    s1, 0x100(s0)                # region 4: may be written, but
  lw    a0, 0x100(s0)                # not be read: traps
  lw    a0, 0x120(s0)                # region 5, no rights: traps
  lw    a0, 0(s3)                    # region 6: may be read
  sw    s1, 0(s3)                    # traps
  sw    s1, 0x200(s0)                # region 7: works
  la    s2, back_2
  la    t1, SRAM + 0x100             # no instructions here
  jalr  x0, 0(t1)                    # traps
back_2:
  la    s2, back_3
  la    t1, ITCM + 0x1000
  jalr  x0, 0(t1)                    # traps, region 3 is locked
back_3:
  ecall
done:
  j     done

.align 6
trap_handler:                        # a failed fetch goes on at s2, the rest behind the instruction
  csrr  t3, mcause
  slli  t3, t3, 20
  srli  t3, t3, 20
  addi  t3, t3, -1
  beqz  t3, fetch_failed
  csrr  t4, mepc
  addi  t4, t4, 4
  csrw  mepc, t4
  mret
fetch_failed:
  csrw  mepc, s2
  mret
