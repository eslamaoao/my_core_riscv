# Results

Version 0.1, 24 December 2026.

## In short

| | |
|---|---|
| Does the RTL do the same as the golden model? | Yes. @CYCLES@ clock cycles compared, 136 signals in each, no difference |
| Do all tests pass? | Yes, all @TESTS@ |
| Would the tests find a bug? | 81 of 89 planted bugs were found. The other 8 cannot change anything |
| From an interrupt line to its handler | 9 cycles normally, 42 at most in the measurements. The limit is 100 |
| Size on an FPGA | @SIZE@ |
| Clock on that FPGA | @CLOCK@ |
| Has it run on a board? | Not yet |

## Tests

`node tb/run.js` compiles everything and runs all tests, about 2 minutes.

| Test | What it checks | How much |
|---|---|---|
| `core_page` | The whole core with the 26 programs of the page | 7,389 cycles |
| `core_corner_cases` | Cases that random programs almost never hit | 3,265 cycles |
| `core_hello`, `core_filter`, `core_interrupt` | The example programs | 597 cycles |
| `core_random_1` to `6` | 72 random programs, with interrupts and bit errors at any time | @RANDOM@ cycles |
| `core_more_registers_1`, `2` | 20 random programs on a core with other cycle counts | 24,540 cycles |
| `boot` | From reset: the boot ROM copies a program from the flash and starts it | 1 program |
| `id_golden`, `id_stage`, `id_decoder` | The decode stage alone | 121,299 cycles, 193,444 instructions |
| `ex_fpu_1` to `3` | Floating point against exact arithmetic, all rounding modes and flags | 60,000 calculations |
| `ex_muldiv` | Multiply and divide | 24,000 calculations |
| `if_rvc` | All 16-bit instructions | 50,152 codes |
| `if_icache` | Instruction cache with bit errors and flash errors | 17,186 fetches |
| `pmp` | Memory protection against the page | 60,000 accesses |
| `ecc` | Every error of 1 and 2 bits, and part writes | 46,240 checks |
| `bus_bridge` | Bus with waiting cycles, errors and devices that never answer | 30,000 requests |
| `clic` | Interrupt controller with random settings | 60,000 cycles |

`node tb/run.js full` has ten times as many random programs. The random part of it ran once for this version:
@LONG@ clock cycles, no difference.

### Planted bugs

A test that never fails proves nothing. So a script changed one line of the design at a time, for example `>` into `>=`, and
ran the tests again. Some bugs were not found at first. They showed which tests were missing, and these were added. Now the
tests find 81 of 89 bugs.

The other 8 lines are second safety nets. Another rule stops the same problem earlier, or it cannot happen with the
memories of this design, so changing them has no effect. An example: a fetch may not go to the ITCM while an answer from the
flash is still open. A program can only get from one memory to the other with a jump, and a jump already forgets all open
answers.

## Interrupts

`node tb/core/latency.js` raises an interrupt line in 200 different cycles of a loop.

| While the core runs | Entry | Return |
|---|---|---|
| Calculations, a divide, or loads and stores in the DTCM | 9 | 6 |
| Loads and stores in the SRAM | 9 to 11 | 6 |
| The same, but the bus waits 8 cycles | 9 to 17 | 6 |
| A load across two words, and the bus waits 16 cycles for each | 9 to 42 | 6 |
| The program is in the flash | 9 | 6 to 157 |
| The handler is in the flash | 171 | 6 |

All numbers are clock cycles. *Entry* is from the line going up to the first instruction of the handler in EX, as in
REQ-IRQ-002. *Return* is from MRET in EX to the next instruction of the program in EX.

- Entry meets REQ-IRQ-002 (at most 100) and REQ-IRQ-003 (typically at most 20), as long as the handler is in the ITCM.
- These are measurements, not a proof of the worst case.
- The hardware saves no registers. A handler that uses 16 of them needs 17 more cycles to save them.

## Size

@AREA@

## Clock

@TIMING@

## Where the RTL and the documents differ

| Topic | What the RTL does | Why |
|---|---|---|
| Floating-point results | Always exact | The page calculates with JavaScript. A few of its results have a wrong last bit or a wrong flag |
| PMP region of 4 bytes above 4 GB | Never matches | The page ignores the two highest address bits. The IF spec does not |
| `mnxti` | Can be read. Writing it does nothing | The page does the same |
| `minstret` read in the middle of a program | Up to 2 too small | Instructions in MEM and WB are not counted yet. The page does the same |
| A store across two words, and the bus reports an error for the second one | The first word is already written | Nothing can take it back. The trap tells software about it |
| A load from the flash over the bus | Fails with the limit of 16 waiting cycles | The flash needs about 48 cycles. The MEM spec has to allow more for the flash, or `BUS_TIMEOUT` has to be larger |
| ITCM and DTCM after power-up | Must be written once before they are read | Their check bits are random at first. The boot program does it |
| Inside of some blocks | IF checks two addresses at the same time, the interrupt controller searches one cycle ahead, and `itcm_kill` is not connected | Shorter paths. What the blocks do in each cycle is the same |
| Interrupt controller | Has the registers of the old CLIC draft, as in the WB spec and the page | The RISC-V group has replaced this draft with ACLIC, which is not ratified yet |

## What is not done yet

- The official RISC-V tests. They need the RISC-V compiler, which is not installed yet.
- A board. The clock and size numbers come from Vivado, not from a running FPGA.
- FreeRTOS, CoreMark, and start code for C programs.
- The chip around the core: SRAM, flash controller, peripherals, watchdog, SHA-256 and AES.
- Secure boot. The boot program checks only that there is an image, not who made it.
- Debug over JTAG.
- A clock gate for sleep. The core tells when it sleeps, but its clock keeps running.
- The chip layout with an open PDK: area in mm², power, and speed in the slowest corner.
- A proof of the worst-case execution time.

## Make these numbers again

```powershell
node tb/run.js
node tb/core/latency.js
vivado -mode batch -source scripts/fpga/build.tcl
vivado -mode batch -source scripts/fpga/build.tcl -tclargs xc7a100tcsg324-1 MUL_LAT 2 FPU_ADDMUL_LAT 5 OUT build/fpga_more
```
