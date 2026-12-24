# How to put the core into a chip

The block for a chip is [`rv_rt_top`](../../rtl/top/rv_rt_top.sv). It has the core, ITCM, DTCM, boot ROM, interrupt
controller and timer inside. The compile order of the files is in [`rv_rt.f`](../../rtl/rv_rt.f).

[`tb_boot.sv`](../../tb/core/tb_boot.sv) shows a complete connection, and
[`tb_bus_model.sv`](../../tb/core/tb_bus_model.sv) is a model of everything around the core.

## What the chip has to provide

| Part | Connected to | What it must do |
|---|---|---|
| Clock and reset | `i_clk`, `i_rst_n` | One clock. Reset is active low for at least 2 clock cycles, and is released with the clock |
| Fixed values | `i_boot_addr`, `i_mtvec_addr`, `i_hart_id` | First address after reset (boot ROM: `0x0001_0000`), first trap handler (a multiple of 64), number of the core |
| Bus | AHB-Lite signals | SRAM, peripherals, and the flash for data |
| Flash for code | `o_refill_...`, `i_refill_...` | Gives 8 words for each request, see below |
| Bridge from AHB to APB | `i_psel_...`, `i_paddr`, ... | Reaches the registers of the interrupt controller and the timer |
| Interrupts | `i_irq_lines` | Up to 63 lines. Line 7 is not used, it is the timer |
| Safety island | `o_itcm_ecc_...`, `o_dtcm_ecc_...` | Counts the repaired and the fatal memory errors. One pulse for each |

## Memory map

| Address | Size | What | Reached over |
|---|---|---|---|
| `0x0001_0000` | 32 KB | Boot ROM | inside |
| `0x1000_0000` | 128 KB | ITCM | inside |
| `0x2000_0000` | 64 KB | DTCM | inside |
| `0x3000_0000` | 256 KB | SRAM | AHB-Lite |
| `0x4000_0000` | 64 KB | Peripherals | AHB-Lite |
| `0x6000_0000` | 16 MB | Flash | AHB-Lite for data, refill port for code |

To move a memory, change [`memory_map_pkg.sv`](../../rtl/common/memory_map_pkg.sv). An access to any other address traps
inside the core and never reaches the bus.

Where the registers of the interrupt controller and the timer are in the peripheral area is the decision of the chip. The
tests and examples use `0x4000_8000` (64 registers of 4 bytes) and `0x4000_2000` (4 registers).

## Bus

- Only single transfers of 1, 2 or 4 bytes, and always aligned. There are no bursts.
- `HPROT[1]` is 1 for machine mode. `HMASTLOCK` is 1 during an atomic operation.
- An error response takes two cycles, as in the AHB-Lite standard.
- If a device needs more than 16 waiting cycles, the core gets an error and goes on. The limit is the parameter
  `BUS_TIMEOUT`. The next transfer starts when the bus has ended the old one with `HREADY` = 1.
- The flash needs about 48 cycles for a word, so a chip needs a larger limit to read data from it.
- `HADDR` and `HTRANS` come late in the clock cycle, directly from the address adder and the protection check. Keep the
  address decoder of the bus small.

## Flash lines for the instruction cache

1. `o_refill_req` goes to 1. `o_refill_addr` is the start of a line, a multiple of 32.
2. The flash controller takes the request with `i_refill_gnt` = 1.
3. In later cycles it gives the 8 words in order. Each one comes with `i_refill_rvalid` = 1, with any time between them.
4. `i_refill_err` = 1 marks a word that could not be read.

## Interrupt lines

They may change at any time, two flip-flops in the interrupt controller catch them. A pulse must be longer than one clock
cycle. The registers are described in [`clic.sv`](../../rtl/irq/clic.sv) and [`mtimer.sv`](../../rtl/irq/mtimer.sv).

## Program in the flash

The boot ROM copies the program to the ITCM and starts it. It expects these words at the start of the flash:

| Offset | Word |
|---|---|
| `0x0` | `0x5452_5652`, the letters "RVRT" |
| `0x4` | Number of words to copy |
| `0x8` | Address to start at |
| `0xC` | Not used |
| `0x10` | The program |

[`image_example.s`](../../fw/boot/image_example.s) is a complete example. If the first word is wrong, the core sleeps.

## For a chip and not an FPGA

- Replace the inside of [`ram_1rw.sv`](../../rtl/common/ram_1rw.sv) with the memory macros of the process: 32768 x 39 bits
  (ITCM), 16384 x 39 (DTCM), 2 of 512 x 33 and 2 of 64 x 22 (instruction cache).
- Replace the inside of [`boot_rom.sv`](../../rtl/memories/boot_rom.sv) with a ROM macro: 8192 x 32 bits.
- `o_core_sleep` tells when the core sleeps. There is no clock gate yet.
