# ------------------------------------------------------------------------------
# File   : interrupt.s
# Owner  : Eslam Ashraf
# Brief  : Counts in the main program, and an interrupt switches the LEDs
# ------------------------------------------------------------------------------
# The next line raises interrupt line 16 in clock cycle 120, for the test:
# irq 16 at 120
#
#   node tb/run.js fw/examples/interrupt.s
# ------------------------------------------------------------------------------

.clic 16, 10, 1                     # line 16: level 10, own handler
  la    t0, table
  csrw  mtvt, t0
  li    s0, 0                       # counts rounds
  li    s1, 0                       # set by the interrupt
  csrsi mstatus, 8                  # interrupts on
main:
  addi  s0, s0, 1
  beqz  s1, main                    # until the interrupt has come
done:
  j     done

.align 6
table:
  .space 64
  .word on_line_16

on_line_16:
  la    t1, LED
  li    t2, 0xFF
  sw    t2, 0(t1)
  li    s1, 1
  mret
