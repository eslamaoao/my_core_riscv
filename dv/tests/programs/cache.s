# Three pieces of code that share one place (set) in the instruction cache. It has two ways, so
# only two of them fit. The one that was not used for longer has to go. The number of cycles
# shows whether the cache throws away the right one.

  la    s0, FLASH + 0x100
  la    s1, FLASH + 0x900
  la    s2, FLASH + 0x1100
  jalr  ra, 0(s0)                    # miss
  jalr  ra, 0(s1)                    # miss, now both ways are full
  jalr  ra, 0(s0)                    # hit
  jalr  ra, 0(s2)                    # miss, and the second one has to go
  jalr  ra, 0(s0)                    # hit, because it was used just before
  jalr  ra, 0(s2)                    # hit
  jalr  ra, 0(s1)                    # miss
done:
  j     done

.org FLASH + 0x100
  addi  a0, a0, 1
  jr    ra
.org FLASH + 0x900
  addi  a1, a1, 1
  jr    ra
.org FLASH + 0x1100
  addi  a2, a2, 1
  jr    ra
