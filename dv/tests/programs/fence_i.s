# FENCE.I while the instruction cache still fetches a line. The line is thrown away, and the
# program must go on in the right place.

  .org  FLASH + 0x100
start:
  li    s0, 1
again:
  fence.i                            # the next line is already on its way
  addi  a0, a0, 1
  nop
  nop
  nop
  j     next_line
  .align 5
next_line:
  addi  a1, a1, 1
  fence.i
  addi  a2, a2, 1
  fence.i
  addi  a3, a3, 1
  nop
  nop
  nop
  addi  s0, s0, -1
  bnez  s0, again
  j     hold

# The divide holds the FENCE.I in ID. Meanwhile the cache starts to fetch the next line.
  .align 5
hold:
  nop
  nop
  nop
  nop
  nop
  nop
  div   a4, a1, a2
  fence.i                            # the last word of a line
  addi  a5, a5, 1
done:
  j     done
