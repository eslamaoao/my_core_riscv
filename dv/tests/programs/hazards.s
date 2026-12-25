# Every operand from every place: the result it needs is 1, 2, 3 or 4 instructions old. With
# ADD in front it comes from EX, MEM, WB or the register file. With a load in front, the next
# instruction has to wait one cycle.

  la    s0, DTCM + 64
  li    s1, 0x3F800000               # 1.0
  li    s2, 0x40000000               # 2.0
  li    s3, 0x40400000               # 3.0
  sw    s1, 0(s0)
  sw    s2, 4(s0)
  sw    s3, 8(s0)

# A load, then the operand rs1, rs2 or rs3
  lw    a0, 0(s0)
  fmadd.s a1, a0, s2, s3, rne
  lw    a0, 4(s0)
  fmadd.s a2, s1, a0, s3, rne
  lw    a0, 8(s0)
  fmadd.s a3, s1, s2, a0, rne
  lw    a0, 0(s0)
  nop
  fnmsub.s a4, s1, s2, a0, rne
  lw    a0, 4(s0)
  nop
  nop
  fmsub.s a5, s1, s2, a0, rne
  lw    a0, 8(s0)
  lw    a6, 0(s0)
  fmadd.s a7, a6, a0, a6, rne        # two loads at once

# The same with an instruction that is ready in EX
  addi  t0, s1, 1
  fmadd.s a1, t0, s2, s3, rne
  addi  t0, s1, 2
  fmadd.s a2, s2, t0, s3, rne
  addi  t0, s1, 3
  fmadd.s a3, s2, s3, t0, rne
  addi  t0, s1, 4
  nop
  fmadd.s a4, t0, t0, t0, rne
  addi  t0, s1, 5
  nop
  nop
  fmadd.s a5, t0, t0, t0, rne
  addi  t0, s1, 6
  nop
  nop
  nop
  fmadd.s a6, t0, t0, t0, rne

# The newest result counts, not an older one of the same register
  addi  t1, x0, 1
  addi  t1, x0, 2
  addi  t1, x0, 3
  add   a0, t1, t1
  lw    t1, 0(s0)
  addi  t1, x0, 4
  add   a1, t1, t1
  addi  t1, x0, 5
  lw    t1, 4(s0)
  add   a2, t1, t1

# x0 is never forwarded
  addi  x0, s1, 7
  add   a3, x0, x0
  lw    x0, 0(s0)
  add   a4, x0, x0

# A loaded address, a loaded branch operand, a loaded store value
  addi  t2, s0, 4
  sw    t2, 12(s0)
  lw    t3, 12(s0)
  lw    a5, 0(t3)
  beq   a5, s2, equal
  addi  a6, x0, 99
equal:
  lw    t4, 8(s0)
  sw    t4, 16(s0)
  mul   t5, t4, t4
  div   t6, t5, t4
  add   a7, t6, t5
done:
  j     done
