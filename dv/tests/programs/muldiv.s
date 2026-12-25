# Multiply and divide with the special numbers: 0, 1, -1, the biggest and the smallest. All
# eight operations for every pair. The results stay in the DTCM.

  la    s0, pairs
  la    s1, DTCM + 0x100
  li    s2, 8
next:
  lw    a0, 0(s0)
  lw    a1, 4(s0)
  mul   t0, a0, a1
  mulh  t1, a0, a1
  mulhsu t2, a0, a1
  mulhu t3, a0, a1
  sw    t0, 0(s1)
  sw    t1, 4(s1)
  sw    t2, 8(s1)
  sw    t3, 12(s1)
  div   t0, a0, a1
  divu  t1, a0, a1
  rem   t2, a0, a1
  remu  t3, a0, a1
  sw    t0, 16(s1)
  sw    t1, 20(s1)
  sw    t2, 24(s1)
  sw    t3, 28(s1)
  addi  s0, s0, 8
  addi  s1, s1, 32
  addi  s2, s2, -1
  bnez  s2, next
done:
  j     done

.align 2
pairs:
  .word 0x80000000, 0xFFFFFFFF       # the only signed divide that does not fit
  .word 0xFFFFFFF9, 0                # -7 by zero
  .word 7, 0
  .word 0xFFFFFFFB, 3                # -5 and 3
  .word 5, 0xFFFFFFFD                # 5 and -3
  .word 0xFFFFFFFF, 0xFFFFFFFF
  .word 0x7FFFFFFF, 0x80000000
  .word 1, 0x80000000
