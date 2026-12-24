# ------------------------------------------------------------------------------
# File   : image_example.s
# Owner  : Eslam Ashraf
# Brief  : A small program in the flash, as the boot ROM expects it
# ------------------------------------------------------------------------------
# It is copied to the ITCM, switches some LEDs on and writes "OK" to the UART. The
# code does not contain its own address, so it also works after the copy.
# ------------------------------------------------------------------------------

.org FLASH
  .word 0x54525652                  # "RVRT"
  .word 10                          # words to copy
  .word ITCM                        # start address
  .word 0
  li    s0, 0x40000000              # devices
  li    t0, 0x5A
  sw    t0, 16(s0)                  # LEDs
  li    t0, 79                      # O
  sb    t0, 0(s0)                   # UART
  li    t0, 75                      # K
  sb    t0, 0(s0)
  nop
  nop
done_in_flash:
  jal   x0, 0
