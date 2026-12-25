# Every rule of the load/store unit is broken once (lsu_split.sv). Nothing may reach a memory.

  li    s1, 0x11223344
  li    s2, 0x50000000               # nothing is there
  lw    a0, 0(s2)
  sw    s1, 0(s2)
  amoadd.w a0, s1, (s2)
  la    s3, DTCM + 0xFFFE            # the last two bytes of the DTCM
  lw    a0, 0(s3)                    # the second word has no memory
  sw    s1, 0(s3)
  la    s3, PERIPH
  lh    a0, 0x11(s3)                 # a device needs an aligned access
  sw    s1, 0x12(s3)
  amoswap.w a0, s1, (s3)             # no atomics on a device
  la    s4, ROM
  lw    a0, 0(s4)                    # the boot ROM can be read
  sw    s1, 0(s4)                    # but not written
  amoor.w a0, s1, (s4)
  la    s5, FLASH + 0x1000
  lw    a0, 0(s5)                    # the same for the flash
  sb    s1, 0(s5)
  amoand.w a0, s1, (s5)
  la    s6, ITCM + 0x1000
  sw    s1, 0(s6)                    # the ITCM can be written
  lw    a0, 0(s6)
  amomin.w a0, s1, (s6)              # but has no atomics
  la    s7, DTCM + 0x41
  lr.w  a0, (s7)                     # atomics must be aligned
  sc.w  a0, s1, (s7)
  amomaxu.w a0, s1, (s7)

# An atomic that finds the memory busy. A byte store in the DTCM needs two cycles, because of
# its check bits.
  la    s8, DTCM + 0x80
  sb    s1, 5(s8)
  amoadd.w a0, s1, (s8)

# The same on the bus
  la    s8, SRAM + 0x40
  sw    s1, 0(s8)
  amoadd.w a0, s1, (s8)
  sw    s1, 4(s8)
  sw    s1, 8(s8)
  amomin.w a1, a0, (s8)
  sh    s1, 5(s8)
  lr.w  a2, (s8)
  sc.w  a3, s1, (s8)
done:
  j     done

.align 6
trap_handler:
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  mret
