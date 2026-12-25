# Interrupts of the same level: the higher number wins. The lines are chosen so that there is a
# tie in every round of the search in the interrupt controller. Every handler writes its number
# into a list, so the order can be seen in the memory.
#
# irq 16 at 60
# irq 18 at 60
# irq 19 at 60
# irq 20 at 60
# irq 24 at 60
# irq 28 at 60
# irq 40 at 60
# irq 60 at 60
#
# Then software gives line 18 a higher level than 19, and both come at once.
# irq 18 at 460
# irq 19 at 460
#
# Then a low one waits while mnxti is read with a threshold above it, and below it.
# irq 17 at 610
#
# At last, 18 and 19 both wait, and software changes twice which of them is more urgent.
# irq 18 at 675
# irq 19 at 675

.clic 16, 10, 1
.clic 17, 5, 0
.clic 18, 10, 1
.clic 19, 10, 1
.clic 20, 10, 1
.clic 24, 10, 1
.clic 28, 10, 1
.clic 40, 10, 1
.clic 60, 10, 1

  la    t0, table
  csrw  mtvt, t0
  la    s0, DTCM + 0x100             # the list
  csrsi mstatus, 8

  li    s1, 20                       # the eight handlers run in between
wait_1:
  addi  s1, s1, -1
  bnez  s1, wait_1

  li    t0, 0x40008048               # register of line 18
  li    t1, 0x1E030100               # level 30, edge, own handler, switched on
  sw    t1, 0(t0)
  li    s1, 20
wait_2:
  addi  s1, s1, -1
  bnez  s1, wait_2

  csrci mstatus, 8                   # from now on the program looks itself
  li    s1, 10
wait_3:
  addi  s1, s1, -1
  bnez  s1, wait_3
  csrwi mintthresh, 8
  csrr  a0, mnxti                    # 0: level 5 is not above 8
  csrwi mintthresh, 5
  csrr  a1, mnxti                    # 0: not above 5 either
  csrwi mintthresh, 4
  csrr  a2, mnxti                    # now it is

  csrwi mintthresh, 0
  li    s1, 10
wait_4:
  addi  s1, s1, -1
  bnez  s1, wait_4
  li    t0, 0x4000804C               # register of line 19. Bit 0 stays 1: it still waits
  li    t1, 0x28030101               # level 40, now it wins against 18
  sw    t1, 0(t0)
  li    t1, 0x0A030101               # level 10, now 18 wins again
  sw    t1, 0(t0)
  csrsi mstatus, 8                   # both are taken, 18 first
  nop
  nop
  nop
done:
  j     done

# All handlers do the same. While interrupts are on again, one of the same level may not come.
.align 6
handler:
  csrr  t2, mcause
  csrr  t3, mepc
  sb    t2, 0(s0)
  addi  s0, s0, 1
  csrsi mstatus, 8
  nop
  nop
  nop
  nop
  csrci mstatus, 8
  csrw  mepc, t3
  csrw  mcause, t2
  mret

.align 6
trap_handler:
  mret

.align 6
table:
  .space 64
  .word handler, handler, handler, handler, handler
  .space 12
  .word handler
  .space 12
  .word handler
  .space 44
  .word handler
  .space 76
  .word handler
