# Every floating-point operation that rounds, in every rounding mode. The rounding mode is in
# the instruction, and then once more in the frm CSR.

  la    s0, numbers
  lw    s1, 0(s0)
  lw    s2, 4(s0)
  lw    s3, 8(s0)
  lw    s4, 12(s0)

# rne
  fadd.s  a0, s1, s2, rne
  fsub.s  a1, s1, s2, rne
  fmul.s  a2, s1, s2, rne
  fdiv.s  a3, s1, s2, rne
  fsqrt.s a4, s1, rne
  fmadd.s a5, s1, s2, s3, rne
  fnmsub.s a6, s1, s2, s3, rne
  fcvt.w.s  t0, s3, rne
  fcvt.wu.s t1, s4, rne
  fcvt.s.w  t2, s1, rne
  fcvt.s.wu t3, s2, rne

# rtz
  fadd.s  a0, s1, s2, rtz
  fsub.s  a1, s1, s2, rtz
  fmul.s  a2, s1, s2, rtz
  fdiv.s  a3, s1, s2, rtz
  fsqrt.s a4, s1, rtz
  fmadd.s a5, s1, s2, s3, rtz
  fnmsub.s a6, s1, s2, s3, rtz
  fcvt.w.s  t0, s3, rtz
  fcvt.wu.s t1, s4, rtz
  fcvt.s.w  t2, s1, rtz
  fcvt.s.wu t3, s2, rtz

# rdn
  fadd.s  a0, s1, s2, rdn
  fsub.s  a1, s1, s2, rdn
  fmul.s  a2, s1, s2, rdn
  fdiv.s  a3, s1, s2, rdn
  fsqrt.s a4, s1, rdn
  fmadd.s a5, s1, s2, s3, rdn
  fnmsub.s a6, s1, s2, s3, rdn
  fcvt.w.s  t0, s3, rdn
  fcvt.wu.s t1, s4, rdn
  fcvt.s.w  t2, s1, rdn
  fcvt.s.wu t3, s2, rdn

# rup
  fadd.s  a0, s1, s2, rup
  fsub.s  a1, s1, s2, rup
  fmul.s  a2, s1, s2, rup
  fdiv.s  a3, s1, s2, rup
  fsqrt.s a4, s1, rup
  fmadd.s a5, s1, s2, s3, rup
  fnmsub.s a6, s1, s2, s3, rup
  fcvt.w.s  t0, s3, rup
  fcvt.wu.s t1, s4, rup
  fcvt.s.w  t2, s1, rup
  fcvt.s.wu t3, s2, rup

# rmm
  fadd.s  a0, s1, s2, rmm
  fsub.s  a1, s1, s2, rmm
  fmul.s  a2, s1, s2, rmm
  fdiv.s  a3, s1, s2, rmm
  fsqrt.s a4, s1, rmm
  fmadd.s a5, s1, s2, s3, rmm
  fnmsub.s a6, s1, s2, s3, rmm
  fcvt.w.s  t0, s3, rmm
  fcvt.wu.s t1, s4, rmm
  fcvt.s.w  t2, s1, rmm
  fcvt.s.wu t3, s2, rmm

# rne, from the CSR
  csrwi frm, 0
  fadd.s  a0, a0, s2, dyn
  fmul.s  a1, a1, s3, dyn
  fsqrt.s a2, s4, dyn
  fcvt.w.s t0, a5, dyn

# rtz, from the CSR
  csrwi frm, 1
  fadd.s  a0, a0, s2, dyn
  fmul.s  a1, a1, s3, dyn
  fsqrt.s a2, s4, dyn
  fcvt.w.s t0, a5, dyn

# rdn, from the CSR
  csrwi frm, 2
  fadd.s  a0, a0, s2, dyn
  fmul.s  a1, a1, s3, dyn
  fsqrt.s a2, s4, dyn
  fcvt.w.s t0, a5, dyn

# rup, from the CSR
  csrwi frm, 3
  fadd.s  a0, a0, s2, dyn
  fmul.s  a1, a1, s3, dyn
  fsqrt.s a2, s4, dyn
  fcvt.w.s t0, a5, dyn

# rmm, from the CSR
  csrwi frm, 4
  fadd.s  a0, a0, s2, dyn
  fmul.s  a1, a1, s3, dyn
  fsqrt.s a2, s4, dyn
  fcvt.w.s t0, a5, dyn

# Flags: invalid, divide by zero, overflow, underflow
  li    t0, 0x7F7FFFFF               # the biggest number
  li    t1, 0x00800000               # the smallest normal one
  li    t2, 0xBF800000               # -1
  fsqrt.s a0, t2, rne
  fdiv.s  a1, s1, x0, rne
  fmul.s  a2, t0, t0, rne
  fmul.s  a3, t1, t1, rne
  fclass.s a4, a0
  fclass.s a5, a1
  fmin.s  a0, a0, s1
  fmax.s  a1, a1, s1
  feq.s   a2, s1, s1
  flt.s   a3, s2, s1
  fle.s   a4, s1, s2
  fsgnj.s  a5, s1, t2
  fsgnjn.s a6, s1, t2
  fsgnjx.s a7, t2, t2
  csrr  t3, fflags

# Quotients below 1 in every direction: there the last bits come from the rest of the division
  li    t0, 0x3F800000               # 1
  li    t1, 0x40400000               # 3
  li    t2, 0x40E00000               # 7
  fdiv.s a0, t0, t1, rne
  fdiv.s a1, t0, t1, rup
  fdiv.s a2, t0, t1, rdn
  fdiv.s a3, t0, t2, rup
  fdiv.s a4, t0, t2, rmm
  fdiv.s a5, s2, s1, rup
  fdiv.s a6, s2, s1, rtz

# A bit too small for a normal number, but not any more after rounding: no underflow
  csrwi fflags, 0
  li    t0, 0x007FFFFF
  li    t1, 0x3F800001
  fmul.s a7, t0, t1, rne
  csrr  t3, fflags
  fmul.s a7, t0, t1, rtz             # rounded down it is too small: underflow
  csrr  t3, fflags

# A rounding mode that does not exist
  csrwi frm, 5
  fadd.s a0, s1, s2, dyn             # illegal instruction
done:
  j     done

.align 6
trap_handler:
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  mret

.align 2
numbers:
  .word 0x40490FDB, 0x402DF854       # pi and e
  .word 0xC0B9999A, 0x4F000001       # -5.8 and a bit more than 2^31
