# Loads and stores in the ITCM, with bit errors. One wrong bit is repaired. Two wrong bits
# make a load trap, and also a store of one byte, because it has to read the word first. A
# store of a whole word does not read, so it makes the word good again.

# flip 1 bit of 0x10001000 at 3
# flip 2 bits of 0x10001004 at 3
# flip 2 bits of 0x10001008 at 3
# flip 2 bits of 0x1000100C at 3
# flip 1 bit of 0x10001010 at 3
# flip 2 bits of 0x10001018 at 3

  la    t0, trap_handler
  csrw  mtvec, t0
  la    a0, words
  lw    a1, 0(a0)                   # repaired
  lw    a2, 4(a0)                   # traps
  sb    a1, 9(a0)                   # traps
  sw    a1, 12(a0)                  # works
  lw    a3, 12(a0)                  # and now this works too
  sb    a1, 17(a0)                  # repaired first, then changed
  lw    a4, 16(a0)
  lw    a5, 22(a0)                  # half of it is in the bad word: traps
done:
  j     done

.align 6
trap_handler:                       # count, remember where, go on behind it
  addi  s0, s0, 1
  csrr  s1, mtval
  add   s2, s2, s1
  csrr  s3, mcause
  csrr  t1, mepc
  addi  t1, t1, 4
  csrw  mepc, t1
  mret

.org ITCM + 0x1000
words:
  .word 0x11111111, 0x22222222, 0x33333333, 0x44444444
  .word 0x55555555, 0x66666666, 0x77777777, 0x88888888
