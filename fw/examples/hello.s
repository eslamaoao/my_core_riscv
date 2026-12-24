# ------------------------------------------------------------------------------
# File   : hello.s
# Owner  : Eslam Ashraf
# Brief  : Writes a text to the UART
# ------------------------------------------------------------------------------
# Run it on the RTL and on the page at the same time:
#   node tb/run.js fw/examples/hello.s
# Or paste it into the core explorer ("Your turn") and press Run.
# ------------------------------------------------------------------------------

  la    a0, text
  la    a1, UART
next:
  lbu   a2, 0(a0)                   # next letter
  beqz  a2, done                    # 0 = end of the text
  sb    a2, 0(a1)
  addi  a0, a0, 1
  j     next
done:
  j     done

.org DTCM
text:
  .word 0x6C6C6548, 0x6F72206F      # "Hello ro"
  .word 0x00216461                  # "ad!"
