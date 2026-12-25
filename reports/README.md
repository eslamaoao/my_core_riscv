# Results

Version 0.1, 25 December 2026.

## In short

| | |
|---|---|
| Does the RTL do the same as the golden model? | Yes. More than 3 million clock cycles compared, 136 signals in each, no difference |
| Do all tests pass? | Yes, all 28 |
| Would the tests find a bug? | 81 of 89 planted bugs were found. The other 8 cannot change anything |
| Is there a UVM environment? | Yes, see [`dv/`](../dv/README.md). 21 tests, 452 of 452 coverage bins, no difference. It finds 78 of the bugs by itself |
| From an interrupt line to its handler | 9 cycles normally, 42 at most in the measurements. The limit is 100 |
| Size on an FPGA | 12,800 LUTs, 3,800 flip-flops, 69 block RAMs, 6 DSPs. That is 20 % of the LUTs of an Artix-7 100T |
| Clock on that FPGA | 28 MHz with the cycle counts of the specs, 57 MHz with more pipeline registers. The goal is 100 MHz |
| Has it run on a board? | Not yet |

## Tests

`node tb/run.js` compiles everything and runs all tests, about 2 minutes.

| Test | What it checks | How much |
|---|---|---|
| `core_page` | The whole core with the 26 programs of the page | 7,389 cycles |
| `core_corner_cases` | Cases that random programs almost never hit | 3,265 cycles |
| `core_hello`, `core_filter`, `core_interrupt` | The example programs | 597 cycles |
| `core_random_1` to `6` | 72 random programs, with interrupts and bit errors at any time | 115,898 cycles |
| `core_more_registers_1`, `2` | 20 random programs on a core with other cycle counts | 27,480 cycles |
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

`node tb/run.js full` has ten times as many random programs. The random part of it ran once for this RTL:
3,088,923 clock cycles, no difference. (Since then the programs have changed a little. They get stuck less often.)

### Planted bugs

A test that never fails proves nothing. So `node tb/planted_bugs.js` changes one line of the design at a time, for example `>`
into `>=`, and runs the tests again. Some bugs were not found at first. They showed which tests were missing, and these were
added. Now the tests find 81 of 89 bugs.

The other 8 lines are second safety nets. Another rule stops the same problem earlier, or it cannot happen with the
memories of this design, so changing them has no effect. An example: a fetch may not go to the ITCM while an answer from the
flash is still open. A program can only get from one memory to the other with a jump, and a jump already forgets all open
answers.

### UVM

`node dv/run.js` runs the UVM environment, about 5 minutes. Its scoreboard is the HTML page, running live next to the RTL:
136 signals in every clock cycle, every bus transfer, and the memory at the end.

| | |
|---|---|
| Tests | 21, all passed |
| Compared with the page | 159 programs, 89,896 clock cycles, 25,343 instructions |
| Coverage | 452 of 452 bins in 26 questions, see the [verification plan](../docs/05-verification-validation/README.md) |
| Planted bugs | 78 of 89 found, 8 are harmless. The other 3 are errors that the page does not know. The tests of the single blocks find them |
| Simulator | ModelSim Starter 10.1d. The environment also compiles and elaborates in Questa Starter 2024.3, but it has not run there yet: the licence file is missing |

What it has found so far:

- No bug in the RTL.
- One limit of the page: it keeps `mcycle` and `minstret` as JavaScript numbers. Above 2^53 they lose their lowest digits. The
  RTL counts right.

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

`rv_rt_top` on an Artix-7 100T (`xc7a100tcsg324-1`), Vivado 2018.2, default settings, after place and route:

| | Used | Of the FPGA |
|---|---|---|
| LUTs | 12,793 | 20 % |
| Flip-flops | 3,825 | 3 % |
| Block RAMs of 36 Kbit | 68.5 | 51 % |
| DSPs | 6 | 3 % |

The size of each block, from a synthesis that keeps the blocks apart (`FLATTEN none`):

| Block | LUTs | Flip-flops | Block RAMs (36 Kbit) | DSPs |
|---|---|---|---|---|
| **Everything** | 13,117 | 3,762 | 68.5 | 6 |
| Core | 9,548 | 2,465 | 2 | 6 |
| - IF, with the instruction cache | 1,939 | 604 | 2 | 0 |
| - ID | 824 | 293 | 0 | 0 |
| - EX | 4,229 | 591 | 0 | 6 |
| - of that, the floating-point unit | 3,026 | 372 | 0 | 2 |
| - MEM | 1,439 | 258 | 0 | 0 |
| - WB, with the CSRs | 970 | 684 | 0 | 0 |
| - Pipeline controller | 147 | 35 | 0 | 0 |
| Interrupt controller, 64 sources | 2,901 | 1,054 | 0 | 0 |
| Timer | 210 | 129 | 0 | 0 |
| ITCM (128 KB) and boot ROM | 183 | 21 | 47 | 0 |
| DTCM (64 KB) | 138 | 18 | 19.5 | 0 |
| Bus bridge | 59 | 75 | 0 | 0 |

## Clock

After place and route, on the slowest version of this FPGA (speed grade -1):

| Settings | Clock | What limits it |
|---|---|---|
| Default: the cycle counts of the specs | 28 MHz | Floating-point multiply-add in 2 cycles |
| `MUL_LAT` 2, `FPU_ADDMUL_LAT` 5 | 57 MHz | Three paths of almost the same length: reading `mnxti` (the search through all 64 interrupt sources), writing one byte into a memory with error correction, and the protection check of a load |

- The goal of 100 MHz (REQ-PPA-003) is not reached on this FPGA. How fast a chip would be is not known yet. That needs a
  synthesis for the open PDK.
- The specs put much work into one cycle. A load, for example, adds the address, checks the memory protection, asks the
  memory, and stops the whole pipeline if the memory is busy. To get much faster, the specs have to allow one more cycle in
  such places. That is a decision for the whole team.
- Floating-point add and multiply need 6 cycles in the fast version, not 2. The EX spec leaves this open until after
  synthesis.
- Paths to and from the pins of the block are not counted.

## Where the RTL and the documents differ

| Topic | What the RTL does | Why |
|---|---|---|
| Floating-point results | Always exact | The page calculates with JavaScript. A few of its results have a wrong last bit or a wrong flag |
| `mcycle` and `minstret` above 2^53 | Exact, 64 bits | The page uses JavaScript numbers, and they are exact only up to 2^53 |
| PMP region of 4 bytes above 4 GB | Never matches | The page ignores the two highest address bits. The IF spec does not |
| `mnxti` | Can be read. Writing it does nothing | The page does the same |
| `minstret` read in the middle of a program | Up to 2 too small | Instructions in MEM and WB are not counted yet. The page does the same |
| A store across two words, and the bus reports an error for the second one | The first word is already written | Nothing can take it back. The trap tells software about it |
| A load from the flash over the bus | Fails with the limit of 16 waiting cycles | The flash needs about 48 cycles. The MEM spec has to allow more for the flash, or `BUS_TIMEOUT` has to be larger |
| ITCM and DTCM after power-up | Must be written once before they are read | Their check bits are random at first. The boot program does it |
| Inside of IF | Checks two addresses at the same time, not one after the choice. `itcm_kill` is not connected | Shorter paths. What IF does in each cycle is the same |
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
node tb/planted_bugs.js
node tb/core/latency.js
node dv/run.js
node dv/planted_bugs.js
vivado -mode batch -source scripts/fpga/build.tcl
vivado -mode batch -source scripts/fpga/build.tcl -tclargs xc7a100tcsg324-1 MUL_LAT 2 FPU_ADDMUL_LAT 5 OUT build/fpga_more
```
