# Two interrupts close together. The more urgent one often comes after the first one is
# accepted, but before it is entered. The first one must still be entered with its own
# number and level, and the second one right after it.
#
# The main program loads from the slow SRAM all the time, so entering an interrupt often
# has to wait for the bus.

# irq 16 at 60
# irq 17 at 60
# irq 16 at 121
# irq 17 at 122
# irq 16 at 183
# irq 17 at 185
# irq 16 at 246
# irq 17 at 249
# irq 16 at 310
# irq 17 at 314
# irq 16 at 375
# irq 17 at 380
# irq 16 at 436
# irq 17 at 442
# irq 16 at 498
# irq 17 at 505
# irq 16 at 561
# irq 17 at 561
# irq 16 at 625
# irq 17 at 626
# irq 16 at 690
# irq 17 at 692
# irq 16 at 751
# irq 17 at 754
# irq 16 at 813
# irq 17 at 817
# irq 16 at 876
# irq 17 at 881
# irq 16 at 940
# irq 17 at 946
# irq 16 at 1005
# irq 17 at 1012
# irq 16 at 1066
# irq 17 at 1066
# irq 16 at 1128
# irq 17 at 1129
# irq 16 at 1191
# irq 17 at 1193
# irq 16 at 1255
# irq 17 at 1258
# irq 16 at 1320
# irq 17 at 1324
# irq 16 at 1381
# irq 17 at 1386
# irq 16 at 1443
# irq 17 at 1449
# irq 16 at 1506
# irq 17 at 1513
# irq 16 at 1570
# irq 17 at 1570
# irq 16 at 1635
# irq 17 at 1636
# irq 16 at 1696
# irq 17 at 1698
# irq 16 at 1758
# irq 17 at 1761
# irq 16 at 1821
# irq 17 at 1825
# irq 16 at 1885
# irq 17 at 1890
# irq 16 at 1950
# irq 17 at 1956
# irq 16 at 2011
# irq 17 at 2018
# irq 16 at 2073
# irq 17 at 2073
# irq 16 at 2136
# irq 17 at 2137
# irq 16 at 2200
# irq 17 at 2202
# irq 16 at 2265
# irq 17 at 2268
# irq 16 at 2326
# irq 17 at 2330
# irq 16 at 2388
# irq 17 at 2393
# irq 16 at 2451
# irq 17 at 2457
# irq 16 at 2515
# irq 17 at 2522

.clic 16, 10, 1
.clic 17, 20, 1
  la    t0, table
  csrw  mtvt, t0
  la    s2, SRAM
  li    s3, 40
  csrsi mstatus, 8
main:
  lw    a0, 0(s2)
  lw    a1, 2(s2)                   # over two words
  add   a2, a0, a1
  sw    a2, 8(s2)
  div   a3, a2, s3
  blt   s5, s3, main                # until all have come
done:
  j     done

.align 6
table:
  .space 64
  .word on_16, on_17
on_16:
  csrr  s6, mepc
  csrr  s7, mcause
  csrsi mstatus, 8                  # a more urgent one may come now
  addi  s4, s4, 1
  csrci mstatus, 8
  csrw  mepc, s6
  csrw  mcause, s7
  mret
on_17:
  addi  s5, s5, 1
  csrr  s8, mcause
  mret

.org SRAM
  .word 0x01020304, 0x05060708
