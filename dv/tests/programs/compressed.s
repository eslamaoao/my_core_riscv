# Every 16-bit instruction, between 32-bit ones. So many 32-bit instructions start in the
# middle of a word.

  la    sp, DTCM + 256
  la    s0, DTCM + 64
  li    a0, 100
  c.nop
  c.addi16sp x2, -64
  c.addi4spn a1, x2, 16
  c.addi4spn s1, x2, 1020
  c.addi16sp x2, 496
  c.addi16sp x2, -496
  c.li  a2, -7
  c.lui a3, 5
  c.lui a4, -3
  c.addi a2, 31
  c.swsp a2, 0(sp)
  c.swsp a3, 252(sp)
  c.lwsp a4, 0(sp)
  c.lwsp a5, 252(sp)
  c.add a4, a5
  c.sw  a4, 0(s0)
  c.sw  a5, 124(s0)
  c.lw  a1, 0(s0)
  c.lw  a1, 124(s0)
  c.mv  s1, a1
  c.slli s1, 7
  c.srli s1, 3
  c.srai s1, 2
  c.andi s1, -9
  c.sub a4, s1
  c.xor a4, a1
  c.or  a4, a2
  c.and a4, a5
  add   a4, a4, a4
  c.j   over
  c.nop
over:
  c.jal sub_1                        # writes x1
  la    t0, sub_2
  c.jalr t0                          # writes x1
  c.li  a0, 0
  c.beqz a0, zero
  c.nop
zero:
  c.bnez a0, zero                    # not taken
  c.li  a0, 1
  c.bnez a0, one
  c.nop
one:
  c.beqz a0, one                     # not taken
  c.ebreak
  c.nop
done:
  j     done
sub_1:
  c.addi a0, 1
  c.jr  ra
sub_2:
  c.addi a0, 2
  c.jr  ra

.align 6
trap_handler:                        # C.EBREAK has 2 bytes
  csrr  t0, mepc
  addi  t0, t0, 2
  csrw  mepc, t0
  mret
