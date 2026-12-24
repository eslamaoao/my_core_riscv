# ------------------------------------------------------------------------------
# File   : boot.s
# Owner  : Eslam Ashraf
# Brief  : The first code after reset. It copies the program from flash to the ITCM
#          and starts it.
# ------------------------------------------------------------------------------
# The flash starts with a header of 4 words:
#
#   0x0   0x54525652    the letters "RVRT": there is a program
#   0x4   number of words to copy
#   0x8   address to start at
#   0xC   not used
#   0x10  the program
#
# This is not a secure boot yet. REQ-SEC-001 asks for a check of the program with
# SHA-256, and that needs the SHA-256 block of the chip.
#
# After a change, build the ROM again:
#   node fw/asm.js fw/boot/boot.s fw/boot/boot_rom.hex ROM
# ------------------------------------------------------------------------------

.org ROM
reset:
  la    t0, stop                    # if anything fails: stop
  csrw  mtvec, t0

# 1. Is there a program in the flash?
  la    a0, FLASH
  li    t1, 0x54525652
  lw    t0, 0(a0)
  bne   t0, t1, stop
  lw    a1, 4(a0)                   # words to copy
  lw    a3, 8(a0)                   # start address

# 2. Write every word of the fast memories once. After power-up their bits are random,
#    and the check bits do not fit. A read, or a store of one byte, would then fail.
  la    a2, DTCM
  la    a4, DTCM + 0x10000
  jal   t2, clear
  la    a2, ITCM
  la    a4, ITCM + 0x20000
  jal   t2, clear

# 3. Copy the program
  addi  a0, a0, 16
  la    a2, ITCM
copy:
  beqz  a1, start
  lw    t0, 0(a0)
  sw    t0, 0(a2)
  addi  a0, a0, 4
  addi  a2, a2, 4
  addi  a1, a1, -1
  j     copy

# 4. Start it
start:
  la    sp, DTCM + 0x10000          # the stack starts at the end of the DTCM
  fence.i                           # the core must see the new code
  jr    a3

# Writes 0 from a2 up to a4, 16 words in each round
clear:
  sw    x0, 0(a2)
  sw    x0, 4(a2)
  sw    x0, 8(a2)
  sw    x0, 12(a2)
  sw    x0, 16(a2)
  sw    x0, 20(a2)
  sw    x0, 24(a2)
  sw    x0, 28(a2)
  sw    x0, 32(a2)
  sw    x0, 36(a2)
  sw    x0, 40(a2)
  sw    x0, 44(a2)
  sw    x0, 48(a2)
  sw    x0, 52(a2)
  sw    x0, 56(a2)
  sw    x0, 60(a2)
  addi  a2, a2, 64
  bne   a2, a4, clear
  jr    t2

.align 6                            # a trap handler starts at a multiple of 64
stop:
  wfi
  j     stop
