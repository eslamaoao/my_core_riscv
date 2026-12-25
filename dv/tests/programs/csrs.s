# Reads and writes every CSR of the core in machine mode. CSRs that can only be read are
# also written: that is an illegal instruction.

  li    s0, 0x5A5A5A5A

# Trap handling
  csrrw a0, mscratch, s0
  csrrw a0, mscratch, x0
  csrr  s1, mtvec
  csrrw a0, mtvec, s1
  csrr  a0, mtvt
  csrrw a0, mtvt, s1
  csrrw a0, mepc, s0
  csrr  a0, mepc
  csrrw a0, mcause, s0
  csrr  a0, mcause
  csrw  mcause, x0
  csrrw a0, mtval, s0
  csrr  a0, mtval
  csrr  a0, mstatus
  li    a1, 0x00221880
  csrrw a0, mstatus, a1
  csrr  a0, mstatus
  csrw  mstatus, x0
  csrr  a0, misa
  csrrw a0, misa, s0
  csrr  a0, misa

# Interrupts
  csrrw a0, mie, s0
  csrr  a0, mie
  csrrw a0, mip, s0
  csrr  a0, mip
  csrrwi a0, mintthresh, 9
  csrr  a0, mintthresh
  csrw  mintthresh, x0
  csrr  a0, mintstatus
  csrr  a0, mnxti
  csrrw x0, mnxti, s0

# Who is this core?
  csrr  a0, mvendorid
  csrr  a0, marchid
  csrr  a0, mimpid
  csrr  a0, mhartid

# Counters
  csrrwi a0, mcounteren, 7
  csrr  a0, mcounteren
  csrrwi a0, mcountinhibit, 0
  csrr  a0, mcountinhibit
  csrr  a0, mcycle
  csrr  a0, mcycleh
  csrr  a0, minstret
  csrr  a0, minstreth
  li    a1, 0x0012A5A5               # the page counts exactly up to 2^53, so not more than this
  csrrw a0, mcycle, s0
  csrrw a0, mcycleh, a1
  csrrw a0, minstret, s0
  csrrw a0, minstreth, a1
  csrr  a0, cycle
  csrr  a0, cycleh
  csrr  a0, instret
  csrr  a0, instreth
  li    a1, -1                       # the lower half runs over into the upper one
  csrw  mcycle, a1
  csrw  minstret, a1
  nop
  nop
  csrr  a0, mcycleh
  csrr  a0, minstreth

# Floating point
  csrrwi a0, fflags, 31
  csrr  a0, fflags
  csrrwi a0, frm, 2
  csrr  a0, frm
  csrrwi a0, fcsr, 0x15
  csrr  a0, fcsr

# Memory protection. All regions stay off.
  csrrw a0, pmpaddr0, s0
  csrr  a0, pmpaddr0
  csrrw a0, pmpaddr1, s0
  csrr  a0, pmpaddr1
  csrrw a0, pmpaddr2, s0
  csrr  a0, pmpaddr2
  csrrw a0, pmpaddr3, s0
  csrr  a0, pmpaddr3
  csrrw a0, pmpaddr4, s0
  csrr  a0, pmpaddr4
  csrrw a0, pmpaddr5, s0
  csrr  a0, pmpaddr5
  csrrw a0, pmpaddr6, s0
  csrr  a0, pmpaddr6
  csrrw a0, pmpaddr7, s0
  csrr  a0, pmpaddr7
  li    a1, 0x07070707
  csrrw a0, pmpcfg0, a1
  csrr  a0, pmpcfg0
  csrrw a0, pmpcfg1, a1
  csrr  a0, pmpcfg1

# Read-only, or not there at all
  csrw  mhartid, s0
  csrw  cycle, s0
  csrw  mintstatus, s0
  csrr  a0, 0x7C0
done:
  j     done

.align 6
trap_handler:                        # go on behind the illegal instruction
  csrr  t0, mepc
  addi  t0, t0, 4
  csrw  mepc, t0
  mret
