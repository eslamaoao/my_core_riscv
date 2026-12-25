# Writing one byte into a word with wrong bits. One wrong bit is repaired on the way. With two
# wrong bits the store traps, and the word must stay broken: if the new check bits were right,
# nobody would ever notice that the other three bytes are garbage.
#
# flip 1 bit of 0x20000100 at 3
# flip 2 bits of 0x20000104 at 3
# flip 2 bits of 0x20000108 at 3
# flip 1 bit of 0x2000010C at 3

  la    s0, DTCM + 0x100
  li    s1, 0x55667788
  nop
  nop

  sb    s1, 1(s0)                    # repaired, and one byte is new
  lw    a0, 0(s0)
  lw    a0, 0(s0)                    # no wrong bit any more

  sb    s1, 4(s0)                    # traps
  lw    a1, 4(s0)                    # still broken: traps
  sh    s1, 6(s0)                    # traps
  lbu   a1, 5(s0)                    # traps
  sw    s1, 4(s0)                    # a whole new word repairs it
  lw    a1, 4(s0)

  amoadd.w a2, s1, (s0)
  addi  s2, s0, 8
  amoadd.w a2, s1, (s2)              # traps, and writes nothing
  lw    a2, 0(s2)                    # traps
  sw    s1, 6(s0)                    # over two words: the second one is broken
  lw    a3, 12(s0)
done:
  j     done

.org DTCM + 0x100
  .word 0x01020304, 0x05060708, 0x090A0B0C, 0x0D0E0F10

.org ITCM + 0x200
trap_handler:
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  mret
