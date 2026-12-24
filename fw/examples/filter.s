# ------------------------------------------------------------------------------
# File   : filter.s
# Owner  : Eslam Ashraf
# Brief  : A small control loop: filter a sensor value, limit it, write it out
# ------------------------------------------------------------------------------
# A timer interrupt would start this in a real program. Here it runs three times.
# Everything is in the ITCM and the DTCM, so each round needs the same time.
#
#   node tb/run.js fw/examples/filter.s
# ------------------------------------------------------------------------------

  li    s1, 3                       # rounds
  la    s2, samples
  la    s3, weights
round:
  mv    a0, s2
  mv    a1, s3
  li    a2, 8                       # number of samples
  li    a3, 0                       # sum
tap:
  lw    a4, 0(a0)
  lw    a5, 0(a1)
  mul   a4, a4, a5
  add   a3, a3, a4
  addi  a0, a0, 4
  addi  a1, a1, 4
  addi  a2, a2, -1
  bnez  a2, tap

  srai  a3, a3, 6                   # the weights add up to 64
  li    a4, 900                     # upper limit
  blt   a3, a4, in_range
  mv    a3, a4
in_range:
  la    a4, LED
  srli  a5, a3, 2
  sw    a5, 0(a4)                   # output
  sw    a3, 0(s2)                   # becomes the oldest sample of the next round
  addi  s1, s1, -1
  bnez  s1, round
done:
  j     done

.org DTCM
samples:
  .word 100, 120, 90, 700, 1500, 800, 130, 110
weights:
  .word 2, 6, 10, 14, 14, 10, 6, 2
