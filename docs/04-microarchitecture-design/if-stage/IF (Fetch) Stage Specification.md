# RV-RT IF stage specification

Dec 22, 2026 (first version Dec 18) · @Ahmed

This spec defines the instruction fetch (IF) stage of the RV-RT core. IF hands ID one instruction per cycle, together with its address and its fault status. Read sections 1 to 4 first; they explain the whole stage before the block-by-block detail.

- [1. IF at a glance](#1-if-at-a-glance)
  - [The ten blocks](#the-ten-blocks)
  - [Where IF may fetch from](#where-if-may-fetch-from)
- [2. How an instruction moves through IF](#2-how-an-instruction-moves-through-if)
  - [The six steps](#the-six-steps)
  - [Two addresses, not one](#two-addresses-not-one)
  - [Example: mixed 16/32-bit code and a taken branch](#example-mixed-1632-bit-code-and-a-taken-branch)
- [3. Reading this spec](#3-reading-this-spec)
  - [Name key](#name-key)
  - [Conventions](#conventions)
  - [How each block section is laid out](#how-each-block-section-is-laid-out)
- [4. Design decisions](#4-design-decisions)
- [5. B1 · Next-address logic](#5-b1--next-address-logic)
  - [Ports](#ports)
  - [Registers](#registers)
  - [How it works](#how-it-works)
  - [Logic](#logic)
  - [Control events](#control-events)
  - [Timing and cost](#timing-and-cost)
- [6. B2 · Address decoder](#6-b2--address-decoder)
  - [Ports](#ports-1)
  - [How it works](#how-it-works-1)
  - [Logic](#logic-1)
  - [Control events, timing and cost](#control-events-timing-and-cost)
- [7. B3 · PMP checker](#7-b3--pmp-checker)
  - [Ports](#ports-2)
  - [How it works](#how-it-works-2)
  - [Region configuration byte](#region-configuration-byte)
  - [Address matching](#address-matching)
  - [Decision](#decision)
  - [Rules for the CSR file (WB)](#rules-for-the-csr-file-wb)
  - [Control events, timing and cost](#control-events-timing-and-cost-1)
- [8. B4 · Request controller](#8-b4--request-controller)
  - [Ports](#ports-3)
  - [Registers](#registers-1)
  - [The memory handshake](#the-memory-handshake)
  - [How it works](#how-it-works-3)
  - [Logic](#logic-2)
  - [Control events](#control-events-1)
  - [Cost](#cost)
- [9. B5 · ITCM port](#9-b5--itcm-port)
  - [Ports (IF side)](#ports-if-side)
  - [What the ITCM wrapper must do](#what-the-itcm-wrapper-must-do)
  - [Timing](#timing)
- [10. B6 · I-cache](#10-b6--i-cache)
  - [Organization](#organization)
  - [Ports](#ports-4)
  - [Registers](#registers-2)
  - [How it works](#how-it-works-4)
  - [State machine](#state-machine)
  - [Logic](#logic-3)
  - [Control events](#control-events-2)
  - [Timing and cost](#timing-and-cost-1)
- [11. B7 · Prefetch FIFO](#11-b7--prefetch-fifo)
  - [Ports](#ports-5)
  - [Registers](#registers-3)
  - [How it works](#how-it-works-5)
  - [Control events](#control-events-3)
  - [Cost](#cost-1)
- [12. B8 · Aligner and PC register](#12-b8--aligner-and-pc-register)
  - [Ports](#ports-6)
  - [Registers](#registers-4)
  - [How it works](#how-it-works-6)
  - [Logic](#logic-4)
  - [Control events](#control-events-4)
  - [Timing and cost](#timing-and-cost-2)
- [13. B9 · RVC expander](#13-b9--rvc-expander)
  - [Ports](#ports-7)
  - [How it works](#how-it-works-7)
  - [Register fields](#register-fields)
  - [Expansion table](#expansion-table)
  - [Control events, timing and cost](#control-events-timing-and-cost-2)
- [14. B10 · IF/ID register](#14-b10--ifid-register)
  - [Fields](#fields)
  - [Load rule](#load-rule)
  - [What ID must do with each flag](#what-id-must-do-with-each-flag)
- [15. Control events](#15-control-events)
  - [Taken branch](#taken-branch)
  - [fence.i](#fencei)
  - [Vectored interrupt (CLIC)](#vectored-interrupt-clic)
  - [WFI sleep and wake-up](#wfi-sleep-and-wake-up)
  - [Stall from ID](#stall-from-id)
  - [PMP or privilege change](#pmp-or-privilege-change)
- [16. Faults](#16-faults)
  - [Fault causes](#fault-causes)
  - [Other fetch-related exceptions](#other-fetch-related-exceptions)
  - [Fault rules](#fault-rules)
  - [Example: PMP fault in U-mode](#example-pmp-fault-in-u-mode)
- [17. Timing and performance](#17-timing-and-performance)
  - [Latencies](#latencies)
  - [Critical timing path](#critical-timing-path)
  - [Response path](#response-path)
  - [Hardware summary](#hardware-summary)
- [18. More examples](#18-more-examples)
  - [I-cache miss](#i-cache-miss)
  - [Reset and boot from the boot ROM](#reset-and-boot-from-the-boot-rom)
- [19. What IF needs from the other stages](#19-what-if-needs-from-the-other-stages)
- [20. Glossary](#20-glossary)
- [Appendix A. IF stage ports](#appendix-a-if-stage-ports)
  - [Clock, reset and configuration](#clock-reset-and-configuration)
  - [From the pipeline controller](#from-the-pipeline-controller)
  - [To the pipeline controller](#to-the-pipeline-controller)
  - [From the CSR file (WB)](#from-the-csr-file-wb)
  - [To ID (outputs of the IF/ID register)](#to-id-outputs-of-the-ifid-register)
  - [ITCM port](#itcm-port)
  - [QSPI refill port (from the I-cache)](#qspi-refill-port-from-the-i-cache)
- [Appendix B. Wires between blocks](#appendix-b-wires-between-blocks)

## 1. IF at a glance

IF reads 32-bit words from memory, cuts them into 16-bit and 32-bit instructions, expands the 16-bit ones, and passes one instruction per cycle to ID.

| Item | Value |
| --- | --- |
| Throughput | 1 instruction per cycle, for any mix of 16-bit and 32-bit instructions |
| Taken-branch cost | 2 cycles, or 3 when the target is a 32-bit instruction that is not word-aligned (no branch prediction) |
| Instruction memories | Boot ROM (1-cycle access), 128 KB ITCM (1-cycle access) and 16 MB QSPI flash behind a 4 KB I-cache |
| I-cache | 4 KB, 2-way, 32-byte lines, read-only, parity-protected |
| Compressed (16-bit) instructions | Expanded to 32 bits inside IF, so ID decodes only 32-bit instructions |
| Memory protection | 8-region PMP check before every fetch |
| First address after reset | `boot_addr_i`, default `0x0001_0000` (start of the boot ROM) |
| Clock target | 100 MHz |
| Fetch faults | IF never traps. A failed fetch becomes a poisoned instruction that traps when it reaches commit |

### The ten blocks

The blocks form two sides. The request side picks the next address, checks it and sends it to memory. The response side turns the returned words into instructions.

| Block | Name | What it does | Side |
| --- | --- | --- | --- |
| B1 | Next-address logic | Chooses which word to fetch this cycle | Request |
| B2 | Address decoder | Says which memory holds the address: boot ROM, ITCM, flash or none | Request |
| B3 | PMP checker | Says whether the current privilege mode may execute from the address | Request |
| B4 | Request controller | Sends the request, keeps answers in order, turns illegal addresses into fault entries | Request |
| B5 | ITCM port | Wires IF to the 128 KB ITCM and the boot ROM | Request |
| B6 | I-cache | Holds copies of flash code; refills 32-byte lines from the QSPI controller | Request |
| B7 | Prefetch FIFO | Stores up to 3 returned words until they are used | Response |
| B8 | Aligner and PC | Cuts one instruction out of the words at the PC; moves the PC by 2 or 4 | Response |
| B9 | RVC expander | Turns a 16-bit instruction into its 32-bit equivalent | Response |
| B10 | IF/ID register | Holds the result for ID | Response |

### Where IF may fetch from

| Address range | Size | Memory | Fetch allowed |
| --- | --- | --- | --- |
| `0x0001_0000` to `0x0001_7FFF` | 32 KB | Boot ROM | Yes |
| `0x1000_0000` to `0x1001_FFFF` | 128 KB | ITCM | Yes |
| `0x6000_0000` to `0x60FF_FFFF` | 16 MB | QSPI flash, through the I-cache | Yes |
| Any other address | - | DTCM, SRAM, peripherals, unused | No: instruction access fault |

These addresses are proposed until the team agrees on the memory map; the boot ROM size is also a proposal.

Not part of IF: the ITCM array and its ECC, the boot ROM (section 9 lists what IF needs from them), the QSPI flash controller, the pipeline controller, the CSR file, and debug.

## 2. How an instruction moves through IF

Each cycle the request side sends one word address to memory, while the response side turns an earlier word into an instruction for ID. Figure 1 shows both sides.

![IF top-level block diagram in two lanes: request side B1 to B6 with the ITCM and QSPI flash on the right, response side B7 to B10 feeding ID](img/fig01_top.png)

Figure 1. IF top-level block diagram. Top lane: request side. Bottom lane: response side. Red tags are signals from the pipeline controller.

### The six steps

1. **Choose the address.** B1 picks `fa_addr`, the word to fetch: the redirect target if one arrives this cycle, otherwise the next word in sequence.
2. **Check it.** In the same cycle, B2 finds which memory holds it and B3 checks that the current privilege mode may execute there.
3. **Send it.** B4 sends the request to the ITCM or boot ROM (B5) or to the I-cache (B6). An illegal address is never sent; B4 creates a fault entry instead.
4. **Receive the word.** One cycle later (about 160 cycles on an I-cache miss) the word comes back to B4, which pushes it into the FIFO (B7).
5. **Cut out the instruction.** B8 reads the two oldest FIFO words and cuts out the 16-bit or 32-bit instruction that starts at the PC.
6. **Expand and hand over.** B9 expands a 16-bit instruction to 32 bits, and B10 holds the result for ID.

### Two addresses, not one

IF keeps two addresses. `fetch_addr` in B1 is the next word to request, and it can run up to 3 words ahead. `pc` in B8 is the address of the instruction being handed to ID. A redirect sets both to the same target.

### Example: mixed 16/32-bit code and a taken branch

The program sits in the ITCM at `0x1000_0000`; only the last two hex digits of each address are shown.

| Address | Instruction | Size | Encoding |
| --- | --- | --- | --- |
| 00 | `addi x1, x0, 5` | 32 | `0x0050_0093` |
| 04 | `c.addi x1, 1` | 16 | `0x0085` |
| 06 | `add x2, x1, x1` | 32, split across two words | `0x0010_8133` |
| 0A | `c.mv x3, x2` | 16 | `0x818A` |
| 0C | `beq x0, x0, +20` (taken, target 20) | 32 | `0x0000_0A63` |
| 10, 14, 18 | Wrong path | 32 | - |
| 20 | `addi x4, x0, 1` | 32 | `0x0010_0213` |

How the code sits in 32-bit words:

| Word address | Value | Lower half \[15:0\] | Upper half \[31:16\] |
| --- | --- | --- | --- |
| 00 | `0x0050_0093` | addi, low part | addi, high part |
| 04 | `0x8133_0085` | `0085` = c.addi | `8133` = first half of add |
| 08 | `0x818A_0010` | `0010` = second half of add | `818A` = c.mv |
| 0C | `0x0000_0A63` | beq, low part | beq, high part |

Cycle by cycle, with reset released before cycle 1 and `boot_addr_i` = `0x1000_0000`:

| Cycle | Address sent (B1, B4) | Word arriving | FIFO after the cycle | B8 and B9 | B10 loads | In ID |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 00 | - | empty | Nothing to do (case A) | bubble | - |
| 2 | 04 | W00 | empty (word used at once) | pc 00, case C: 32-bit | addi @00 | bubble |
| 3 | 08 | W04 | W04 | pc 04, case D: `0085` expands to `0x0010_8093` | c.addi @04 | addi @00 |
| 4 | 0C | W08 | W08 | pc 06, case H: `{W08[15:0], W04[31:16]}` = `0x0010_8133` | add @06 | c.addi @04 |
| 5 | 10 | W0C | W0C | pc 0A, case E: `818A` expands to `0x0020_01B3` | c.mv @0A | add @06 |
| 6 | 14 | W10 | W10 | pc 0C, case C | beq @0C | c.mv @0A |
| 7 | 18 | W14 | W14 | pc 10, case C (wrong path) | instr @10 | beq @0C |
| 8 | **20** (redirect from EX, same cycle) | W18 dropped (kill) | empty (cleared) | Redirect: nothing delivered | bubble | instr @10, flushed |
| 9 | 24 | W20 | empty | pc 20, case C | addi x4 @20 | bubble |
| 10 | 28 | W24 | ... | ... | ... | addi x4 @20 |

The branch is in EX in cycle 8 and its target is in ID in cycle 10: two bubbles, the 2-cycle penalty. In cycle 4 the split instruction needed W04 and W08, and W08 arrived that same cycle, so no time was lost. The aligner cases A to H are defined in section 12.

## 3. Reading this spec

Signal names follow a fixed pattern: the prefix says which block a signal belongs to, and the suffix says whether it leaves the IF stage.

### Name key

| Prefix or suffix | Meaning | Example |
| --- | --- | --- |
| `_i`, `_o` | Port of the IF stage: input, output. Names without a suffix stay inside IF | `redirect_valid_i` |
| `_ni` | Active-low input (0 = active) | `rst_ni` |
| `fa_` | Fetch address: the word requested this cycle (B1) | `fa_addr` |
| `dec_` | Result of the address decoder (B2) | `dec_itcm` |
| `ic_` | Handshake between B4 and the I-cache (B6) | `ic_req` |
| `itcm_`, `qspi_` | Ports to the ITCM and to the QSPI flash controller | `itcm_gnt_i` |
| `push_` | Entry written into the FIFO (B4 to B7) | `push_data` |
| `e0_`, `e1_` | Oldest and second-oldest FIFO entry, as B8 sees them | `e0_data` |
| `al_` | Output of the aligner (B8) | `al_instr` |
| `ex_` | Output of the RVC expander (B9) | `ex_instr` |
| `id_` | Output of the IF/ID register to ID | `id_pc_o` |
| `vec_` | CLIC vector-table read (interrupt entry) | `vec_wait` |
| `flt`, `cause` | Fetch-fault flag and its 2-bit cause | `al_flt` |
| `_eff` | The value B4 uses this cycle, after a redirect has been applied | `out_eff` |

### Conventions

- 1 means true for every signal except active-low ones. Widths are written `[msb:lsb]`.
- All registers update on the rising edge of `clk_i`. Reset `rst_ni` is asserted asynchronously and released synchronously.
- Addresses are byte addresses. Memory is little-endian: bits \[15:0\] of a word are the halfword at the lower address.
- “Cycle N” is the clock period that ends at rising edge N. A register written at the end of cycle N shows its new value in cycle N+1.
- In the diagrams, black wires carry data and red wires carry control. All diagrams are also in the editable draw.io file [`img/AutoRV_IF_stage.drawio`](img/AutoRV_IF_stage.drawio), one page per figure.

### How each block section is laid out

Sections 5 to 14 cover one block each, always in the same order: its job in one line, a summary table, the diagram, its ports, its registers, how it works in plain steps, the exact logic, its reaction to control events, and its timing and cost.

## 4. Design decisions

| # | Topic | Decision | Why | Cost |
| --- | --- | --- | --- | --- |
| D1 | Compressed instructions | The RVC expander sits in IF | ID decodes only 32-bit instructions | The expander adds delay to the IF response path |
| D2 | Redirect timing | A redirect address reaches memory in the same cycle it arrives | A taken branch costs 2 cycles | Long timing path: EX target, address mux, PMP, ITCM address |
| D3 | Reset address | `boot_addr_i` input, fixed at integration, default `0x0001_0000` (boot ROM) | REQ-BOOT-003 and REQ-SEC-001: an unchangeable boot ROM checks the firmware before it runs | One more fetch range and a 32 KB ROM |
| D4 | Fetch sources | Boot ROM, ITCM and QSPI flash only | Code cannot run from DTCM, SRAM or peripherals | Code cannot be executed from SRAM |
| D5 | I-cache | 4 KB, 2-way, 32-byte lines, LRU, read-only, parity, cleared by `fence.i` | Loops in flash run at 1 word per cycle after the first miss | About 4.5 KB of SRAM and 192 flip-flops |
| D6 | ITCM errors | SECDED ECC inside the ITCM wrapper; a correction costs no extra cycle; an uncorrectable error becomes a fetch fault | IF needs no ECC logic; the ITCM always answers in 1 cycle | 7 check bits per ITCM word; the correction logic is on the response path |
| D7 | Flash access path | Dedicated refill port from the I-cache to the QSPI controller, not the AHB-Lite bus | IF is not a bus master, so fetch needs no bus arbiter | The QSPI controller needs a second port, because the load/store unit also reads flash (over AHB-Lite) |
| D8 | CLIC vectored interrupts | IF reads the handler address from the vector table itself | The table read is checked like any fetch | About 2 extra cycles on interrupt entry |
| D9 | Branch prediction | None: fetch is sequential until a redirect | No speculative state for side-channel attacks; fixed branch cost | Every taken branch costs 2 cycles |
| D10 | Debug | Not in version 1 | Kept for a later revision | No debug hooks in IF |

## 5. B1 · Next-address logic

**Job:** choose the word address that IF requests this cycle.

| Property | Value |
| --- | --- |
| Kind | Sequential: 4 registers, about 66 flip-flops |
| Gets from | Pipeline controller (redirects), B4 (request accepted, vector-table word) |
| Feeds | B2, B3, B4, B5, B6 (`fa_addr`); B4 and B8 (jump to an interrupt handler) |
| Timing | On the IF critical path: redirect target to ITCM address in one cycle |

![B1 next-address logic: next-address mux, vector-table registers, fetch_addr register and +4 incrementer](img/fig02_b1.png)

Figure 2. B1 next-address logic.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i`, `rst_ni` | in | 1, 1 | Top level | Clock and reset |
| `boot_addr_i` | in | 32 | Top level | Fetch address after reset |
| `redirect_valid_i` | in | 1 | Top level | Redirect this cycle |
| `redirect_pc_i` | in | 32 | Top level | Redirect target |
| `redirect_vec_i` | in | 1 | Top level | The redirect target is a CLIC vector-table entry |
| `req_accept` | in | 1 | B4 | The request for `fa_addr` was accepted |
| `vec_resp_valid` | in | 1 | B4 | The vector-table word has arrived on `resp_data` |
| `resp_data` | in | 32 | B4 | Data of the arriving memory answer |
| `fa_addr` | out | 32 | B2, B3, B4, B5, B6 | Word address requested this cycle |
| `vec_wait` | out | 1 | B4 | A vector-table read is in progress |
| `int_redirect` | out | 1 | B4, B8 | Jump to the handler address read from the vector table, this cycle |
| `int_redirect_pc` | out | 32 | B8 | Handler address |

### Registers

| Register | Width | Reset value | Holds |
| --- | --- | --- | --- |
| `fetch_addr` | 32 (bits \[1:0\] always 0) | `{boot_addr_i[31:2], 2'b00}` | Next word to request when no redirect arrives |
| `vec_wait` | 1 | 0 | Waiting for the vector-table word |
| `vec_go` | 1 | 0 | The handler address is ready; drives `int_redirect` for one cycle |
| `vec_target` | 32 | 0 | Handler address read from the vector table, bit 0 cleared |

### How it works

1. **Pick the address.** A redirect wins. If there is none, a pending interrupt-handler jump (`vec_go`) wins. Otherwise B1 sends `fetch_addr`, the next word in sequence.
2. **Move on.** If memory accepted the request, `fetch_addr` becomes the next word (+4). If not, it keeps the same address and tries again next cycle.
3. **Read the vector table (CLIC interrupts only).** A redirect with `redirect_vec_i = 1` points at a table entry, not at code. B1 sets `vec_wait` and fetches that entry like any word. When it arrives, B1 stores the handler address, sets `vec_go`, and in the next cycle jumps there through `int_redirect`. Any new redirect cancels a pending table read.

### Logic

```
// address mux (combinational): the first true line wins
if      (redirect_valid_i) fa_addr = {redirect_pc_i[31:2], 2'b00};
else if (vec_go)           fa_addr = {vec_target[31:2],    2'b00};
else                       fa_addr = fetch_addr;

// end of cycle
fetch_addr <= req_accept ? fa_addr + 4 : fa_addr;
if (vec_resp_valid) { vec_target <= {resp_data[31:1], 1'b0}; vec_wait <= 0; vec_go <= 1; }
```

### Control events

| Event | What B1 does |
| --- | --- |
| Reset | `fetch_addr` loads `boot_addr_i` with bits \[1:0\] cleared; `vec_wait` and `vec_go` clear |
| Redirect | `fa_addr` is the target in the same cycle; `fetch_addr` becomes target + 4 if accepted, else the target |
| Stall (`if_stall_i`) | No effect: the request side keeps running while the FIFO has room |
| Request not accepted | `fetch_addr` keeps `fa_addr`, so the same word is requested again |

### Timing and cost

- `fa_addr` comes combinationally from `redirect_pc_i`. The path EX target, B1 mux, B3 PMP, B4 request, ITCM address pins is the IF critical path. If it misses 100 MHz, the fallback is to register the redirect, which raises the taken-branch cost from 2 to 3 cycles.
- Hardware: a 3-input 30-bit mux, a 30-bit incrementer, about 66 flip-flops.

## 6. B2 · Address decoder

**Job:** say which memory holds `fa_addr`: the boot ROM, the ITCM, QSPI flash, or none.

| Property | Value |
| --- | --- |
| Kind | Combinational, no registers |
| Gets from | B1 (`fa_addr`) |
| Feeds | B4 (`dec_rom`, `dec_itcm`, `dec_flash`) |
| Timing | Small; runs in parallel with B3 |

![B2 address decoder: boot ROM, ITCM and flash range comparators](img/fig03_b2.png)

Figure 3. B2 address decoder.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `fa_addr` | in | 32 | B1 | Word address requested this cycle |
| `dec_rom` | out | 1 | B4, B5 | Address is in `0x0001_0000` to `0x0001_7FFF` |
| `dec_itcm` | out | 1 | B4 | Address is in `0x1000_0000` to `0x1001_FFFF` |
| `dec_flash` | out | 1 | B4 | Address is in `0x6000_0000` to `0x60FF_FFFF` |

### How it works

B2 compares the upper address bits with the three memory ranges. An address in none of them is never sent to any memory and becomes an instruction access fault, so IF cannot execute from DTCM, SRAM or peripherals.

### Logic

```
dec_rom   = (fa_addr[31:15] == 17'h00002);  // 0x0001_0000 >> 15 = 2
dec_itcm  = (fa_addr[31:17] == 15'h0800);   // 0x1000_0000 >> 17 = 0x800
dec_flash = (fa_addr[31:24] ==  8'h60);
```

| `dec_rom` | `dec_itcm` | `dec_flash` | Address is in | What B4 does |
| --- | --- | --- | --- | --- |
| 1 | 0 | 0 | Boot ROM | Sends the request to B5 with `itcm_rom_sel_o` = 1 |
| 0 | 1 | 0 | ITCM | Sends the request to B5 |
| 0 | 0 | 1 | QSPI flash | Sends the request to B6 |
| 0 | 0 | 0 | No instruction memory | Creates a fault entry, cause `01` |
| more than one 1 | | | Cannot happen | - |

### Control events, timing and cost

- No state, so reset, stall and redirect have no effect.
- Hardware: one 17-bit, one 15-bit and one 8-bit equality comparator. If the memory map changes, only the three constants change.

## 7. B3 · PMP checker

**Job:** say whether the current privilege mode may execute from `fa_addr`, using the 8 PMP regions set in the CSR file.

| Property | Value |
| --- | --- |
| Kind | Combinational, no registers |
| Gets from | B1 (`fa_addr`), CSR file (`priv_mode_i`, `pmpcfg_i`, `pmpaddr_i`) |
| Feeds | B4 (`pmp_allow`) |
| Timing | Same cycle as the request, so a denied address never reaches memory. On the IF critical path |

![B3 PMP checker: eight region matchers, priority encoder and M/U decision](img/fig04_b3.png)

Figure 4. B3 PMP checker.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `fa_addr` | in | 32 | B1 | Word address requested this cycle |
| `priv_mode_i` | in | 2 | CSR file | `11` = M-mode, `00` = U-mode |
| `pmpcfg_i` | in | 64 | CSR file | Region i configuration byte = bits \[8i+7:8i\] |
| `pmpaddr_i` | in | 256 | CSR file | Region i address = bits \[32i+31:32i\] |
| `pmp_allow` | out | 1 | B4 | 1 = execution allowed at `fa_addr` |

### How it works

1. Each of the 8 regions checks, in parallel, whether `fa_addr` falls inside it.
2. The lowest-numbered region that matches decides.
3. That region’s X bit says whether execution is allowed. In M-mode the region applies only if it is locked (L = 1); otherwise M-mode may execute anywhere.

After reset the core is in M-mode with every region OFF, so every fetch is allowed and the boot code runs.

### Region configuration byte

| Bit | Name | Meaning | Used by IF |
| --- | --- | --- | --- |
| 0 | R | Reads allowed | No (MEM stage) |
| 1 | W | Writes allowed | No (MEM stage) |
| 2 | X | Execution allowed | **Yes** |
| 4:3 | A | Matching mode: `00` OFF, `01` TOR, `10` NA4, `11` NAPOT | Yes |
| 6:5 | - | Reserved, read as 0 | No |
| 7 | L | Locked: the rule also applies in M-mode | Yes |

### Address matching

`pmpaddr` holds an address divided by 4. B3 compares it with `a = {2'b00, fa_addr[31:2]}`.

| A | Mode | Region i matches when | Example |
| --- | --- | --- | --- |
| `00` | OFF | Never | - |
| `01` | TOR (top of range) | `pmpaddr[i-1] <= a < pmpaddr[i]` (lower bound 0 for region 0) | `pmpaddr0 = 0x0400_0000`, `pmpaddr1 = 0x0400_8000`, region 1 TOR covers `0x1000_0000` to `0x1001_FFFF` |
| `10` | NA4 | `a == pmpaddr[i]` | One 4-byte word |
| `11` | NAPOT | `(a OR m) == (pmpaddr[i] OR m)`, with `m = pmpaddr[i] XOR (pmpaddr[i] + 1)` | `pmpaddr = 0x0400_3FFF` (14 trailing ones) covers 128 KB at `0x1000_0000` |

NAPOT size = 2^(k+3) bytes, where k is the number of trailing ones in `pmpaddr`. The mask `m` makes the compare ignore the address bits inside the region.

### Decision

| Privilege | Region j matched (lowest) | No region matched |
| --- | --- | --- |
| U-mode (`00`) | `X[j]` | 0 (denied) |
| M-mode (`11`) | `L[j] ? X[j] : 1` | 1 (allowed) |

The smallest region is 4 bytes and every fetch is one aligned 4-byte word, so a word is always fully inside or fully outside a region. A 32-bit instruction split across two words is checked twice, once per word.

### Rules for the CSR file (WB)

- Any write to `pmpcfg0`, `pmpcfg1` or `pmpaddr0` to `pmpaddr7` must be followed by a redirect to the next instruction, because words already fetched were checked with the old rules.
- `priv_mode_i` changes only on trap entry or `mret`, and both are followed by a redirect.
- **The redirect comes one cycle after the update.** A redirect is checked in the cycle it arrives (D2), and a register shows its new value only in the next cycle. The pipeline controller guarantees this order, so every fetch from the redirect on is checked with the new rules.

### Control events, timing and cost

- No state, so reset, stall and redirect have no effect.
- Hardware: 8 magnitude comparators (30 bits) for TOR, 8 masked equality comparators for NA4/NAPOT, and an 8-input priority encoder.

## 8. B4 · Request controller

**Job:** decide whether a request goes out this cycle and to which memory, and merge the memory answers and fault entries into one ordered stream for the FIFO.

| Property | Value |
| --- | --- |
| Kind | Mostly combinational, with 4 small state registers (5 flip-flops) |
| Gets from | B1, B2, B3, B5, B6, B7, pipeline controller |
| Feeds | B5 and B6 (requests, kill), B7 (FIFO entries), B1 (accept, vector-table word), controller (`if_idle_o`) |
| Guarantees | Every answer has a free FIFO slot; answers enter the FIFO in request order; no wrong-path answer enters the FIFO |

![B4 request controller: redirect handling, issue logic, fault-entry generator, state registers, answer router, idle logic](img/fig05_b4.png)

Figure 5. B4 request controller.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i`, `rst_ni` | in | 1, 1 | Top level | Clock and reset |
| `fetch_enable_i` | in | 1 | Top level | 0 = send no new requests |
| `redirect_valid_i` | in | 1 | Top level | Flush and redirect this cycle |
| `fa_addr` | in | 32 | B1 | Address to request |
| `vec_wait` | in | 1 | B1 | The current request is a vector-table read |
| `int_redirect` | in | 1 | B1 | Jump to the interrupt handler this cycle |
| `dec_rom`, `dec_itcm`, `dec_flash` | in | 1, 1, 1 | B2 | Which memory holds `fa_addr` |
| `pmp_allow` | in | 1 | B3 | Execution allowed at `fa_addr` |
| `fifo_count` | in | 2 | B7 | Entries stored in the FIFO |
| `itcm_req_o` | out | 1 | ITCM (through B5) | Request to the ITCM or boot ROM |
| `itcm_gnt_i` | in | 1 | ITCM | ITCM accepted the request |
| `itcm_rvalid_i`, `itcm_rdata_i`, `itcm_err_i` | in | 1, 32, 1 | ITCM | ITCM answer |
| `itcm_kill_o` | out | 1 | ITCM | Drop every owed answer |
| `ic_req` | out | 1 | B6 | Request to the I-cache |
| `ic_gnt` | in | 1 | B6 | I-cache accepted the request |
| `ic_rvalid`, `ic_rdata`, `ic_err` | in | 1, 32, 1 | B6 | I-cache answer |
| `ic_kill` | out | 1 | B6 | Drop every owed answer |
| `ic_busy` | in | 1 | B6 | A refill is running |
| `req_accept` | out | 1 | B1 | A request was accepted this cycle |
| `vec_resp_valid` | out | 1 | B1 | The vector-table word is on `resp_data` |
| `resp_data` | out | 32 | B1, B7 | Data of the arriving answer |
| `push_valid`, `push_data`, `push_flt`, `push_cause`, `push_vec` | out | 1, 32, 1, 2, 1 | B7 | Entry to write into the FIFO |
| `if_idle_o` | out | 1 | Top level | Nothing in flight and no refill running |

### Registers

| Register | Width | Reset value | Holds |
| --- | --- | --- | --- |
| `outstanding` | 2 | 0 | Accepted requests whose answer has not arrived and was not killed |
| `tgt_flash` | 1 | 0 | Which memory those requests went to: 0 = ITCM or boot ROM, 1 = I-cache |
| `fault_stop` | 1 | 0 | A fault entry was produced; send nothing until the next redirect |
| `vec_issued` | 1 | 0 | The vector-table request has been accepted |

### The memory handshake

The ITCM (B5) and the I-cache (B6) both follow these rules, so B4 treats them the same way.

1. B4 may raise `req` in any cycle. The memory accepts it by raising `gnt` in the same cycle. A request that is not granted is simply tried again next cycle.
2. Each accepted request gets exactly one answer (`rvalid = 1`) at least one cycle later, unless it is killed.
3. Answers come back in the order the requests were accepted.
4. `kill = 1` in cycle N cancels every request accepted before cycle N. A request accepted in cycle N itself is not cancelled.
5. `err = 1` together with `rvalid = 1` means the word is unusable.

### How it works

Every cycle B4 runs five steps in order.

1. **Apply a redirect.** On a redirect, kill both memories, ignore any answer arriving this cycle, and treat the in-flight count and FIFO as empty.
2. **Decide whether to send.** A request goes out only if fetching is enabled, no fault has stopped fetching, the FIFO will have a free slot for the answer, the address is legal, and it goes to the same memory as the requests still in flight.
3. **Handle an illegal address.** If the address is not in any memory or the PMP denies it, send nothing and push a fault entry instead (once every older answer is in).
4. **Route an arriving answer.** A normal word goes into the FIFO. A vector-table word goes to B1 instead. A word with an error becomes a fault entry.
5. **Update the registers.**

Why “same memory”: the ITCM and the boot ROM answer in 1 cycle and an I-cache miss takes about 160, so their answer could overtake a flash answer. B4 switches memory only when nothing is in flight.

### Logic

```
// Step 1: values for this cycle after a redirect
redir   = redirect_valid_i | int_redirect;     // raises itcm_kill_o and ic_kill
out_eff = redir            ? 0 : outstanding;
cnt_eff = redirect_valid_i ? 0 : fifo_count;   // B7 is cleared
fs_eff  = redir            ? 0 : fault_stop;
vis_eff = redirect_valid_i ? 0 : vec_issued;

// Step 2: send a request?
room     = (cnt_eff + out_eff) < 3;
want     = fetch_enable_i & ~fs_eff & room & ~(vec_wait & vis_eff);
legal    = (dec_rom | dec_itcm | dec_flash) & pmp_allow;
same_mem = (out_eff == 0) | (tgt_flash == dec_flash);
issue    = want & legal & same_mem;
itcm_req_o = issue & (dec_itcm | dec_rom);
ic_req     = issue & dec_flash;
req_accept = (itcm_req_o & itcm_gnt_i) | (ic_req & ic_gnt);

// Step 3: fault entry for an illegal address
fault_new = want & ~legal & (out_eff == 0);
cause     = (dec_rom | dec_itcm | dec_flash) ? 2'b00 : 2'b01;   // 00 PMP, 01 no memory
// push: push_flt = 1, push_data = 0, push_vec = vec_wait

// Step 4: arriving answer (data and err from the memory in tgt_flash)
resp_v = ~redir & (itcm_rvalid_i | ic_rvalid);

// Step 5: end of cycle
outstanding <= out_eff + req_accept - resp_v;
tgt_flash   <= req_accept ? dec_flash : tgt_flash;
fault_stop  <= fs_eff | fault_new | (resp_v & err);
vec_issued  <= vis_eff | (vec_wait & req_accept);
if_idle_o    = (outstanding == 0) & ~ic_busy;
```

| Arriving answer | `vec_wait` | Error | Action |
| --- | --- | --- | --- |
| Yes | 0 | No | Push the word (`push_flt = 0`) |
| Yes | 0 | Yes | Push a fault entry: cause `10` (ITCM ECC) or `11` (flash); set `fault_stop` |
| Yes | 1 | No | Do not push. Raise `vec_resp_valid`; B1 takes the handler address |
| Yes | 1 | Yes | Push a fault entry with `push_vec = 1`; set `fault_stop` |

A fault entry and a memory answer never arrive in the same cycle: a fault entry needs `out_eff == 0`, and then no answer is due.

### Control events

| Event | What B4 does |
| --- | --- |
| Reset | All registers clear; the first request can go out in the first cycle after reset |
| Redirect | Kill both memories, drop the arriving answer, count 0 in flight, clear `fault_stop` and `vec_issued`, then request the target in the same cycle |
| `int_redirect` | Same as a redirect, but the FIFO is not cleared (it is already empty) |
| Stall (`if_stall_i`) | No direct effect; requests continue while the FIFO has room |
| `fetch_enable_i = 0` | No new requests; answers in flight still arrive and are pushed; `if_idle_o` rises when they are done |

### Cost

About 5 flip-flops, a 2-bit adder for the room check, and the 32-bit answer mux.

## 9. B5 · ITCM port

**Job:** connect IF to the 128 KB ITCM and the boot ROM. Inside IF this is only wiring; this section also lists what the ITCM wrapper (outside IF) must do.

| Property | Value |
| --- | --- |
| Kind | Wiring only (no logic inside IF) |
| Gets from | B1 (address bits), B2 (`dec_rom`), B4 (request, kill) |
| Feeds | ITCM wrapper; its answers go back to B4 |
| Timing | Answer always 1 cycle after acceptance, also when ECC corrects an error |

![B5 ITCM port wiring and the ITCM wrapper: arbiter, SRAM with ECC, check, correct and answer control](img/fig06_b5.png)

Figure 6. B5 ITCM port and ITCM wrapper.

### Ports (IF side)

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `fa_addr[16:2]` | in | 15 | B1 | Word index inside the ITCM |
| `itcm_req_o` | out | 1 | ITCM wrapper (from B4) | Read request |
| `itcm_addr_o` | out | 15 | ITCM wrapper | Equal to `fa_addr[16:2]`. The boot ROM uses the low 13 bits |
| `itcm_rom_sel_o` | out | 1 | ITCM wrapper | Equal to `dec_rom`: 1 = read the boot ROM, 0 = read the ITCM |
| `itcm_kill_o` | out | 1 | ITCM wrapper (from B4) | Drop every owed answer |
| `itcm_gnt_i` | in | 1 | B4 | Request accepted this cycle |
| `itcm_rvalid_i` | in | 1 | B4 | Answer valid |
| `itcm_rdata_i` | in | 32 | B4 | Answer data, already corrected by ECC |
| `itcm_err_i` | in | 1 | B4 | Uncorrectable error |

### What the ITCM wrapper must do

| # | Requirement |
| --- | --- |
| R1 | Array: 32,768 words of 39 bits (32 data + 7 SECDED check bits), single-port synchronous SRAM |
| R2 | The port is shared by IF (reads) and the load/store unit (reads and writes, to load code and read tables). The load/store unit has priority; IF sees `itcm_gnt_i = 0` in that cycle |
| R3 | Follow the handshake rules of section 8 |
| R4 | Check and correct in the cycle the data leaves the SRAM, so the access time never changes |
| R5 | No error: `itcm_rvalid_i = 1` one cycle after acceptance, with the data as read |
| R6 | Single-bit error: same timing, with the corrected data. Report the correction to the safety island |
| R7 | Double-bit error: same timing, with `itcm_err_i = 1`. Report it to the safety island |
| R8 | Kill: give no answer for requests accepted before the kill cycle, including an answer due in the kill cycle itself |
| R9 | IF never writes the ITCM |
| R10 | When `itcm_rom_sel_o` = 1, read the boot ROM instead, with the same handshake and the same 1-cycle timing. The ROM is read only |

### Timing

| Case | Cycle N | Cycle N+1 | Cycle N+2 |
| --- | --- | --- | --- |
| Normal read | `req` = 1, `gnt` = 1 | `rvalid` = 1, data | - |
| Single-bit error | `req` = 1, `gnt` = 1 | `rvalid` = 1, corrected data | - |
| Double-bit error | `req` = 1, `gnt` = 1 | `rvalid` = 1, `err` = 1 | - |
| Load/store unit uses the port | `req` = 1, `gnt` = 0 | Request again | - |

In normal operation the ITCM delivers one word per cycle, enough for one instruction per cycle.

## 10. B6 · I-cache

**Job:** keep copies of recently used flash code so that loops in flash run as fast as code in the ITCM.

| Property | Value |
| --- | --- |
| Kind | 4 KB, 2-way set-associative, read-only cache with a 5-state controller |
| Gets from | B4 (request, kill), B1 (address), controller (`icache_inv_i`), QSPI controller (line data) |
| Feeds | B4 (answers, `ic_busy`), QSPI controller (line requests) |
| Timing | Hit: 1 cycle. Miss: about 160 cycles to read a 32-byte line from flash |

Figure 7 shows the datapath and Figure 7b the controller state machine.

![B6 I-cache: address split, tag and data RAMs, compare, way and answer muxes, FSM, refill registers, QSPI refill port](img/fig07_b6.png)

Figure 7. B6 I-cache datapath.

![B6 I-cache controller state machine: IDLE, LOOKUP, REFILL_REQ, REFILL, RESPOND and their transitions](img/fig07b_b6_fsm.png)

Figure 7b. B6 I-cache controller state machine.

### Organization

| Parameter | Value |
| --- | --- |
| Capacity | 4 KB of instructions |
| Associativity | 2 ways |
| Line size | 32 bytes = 8 words |
| Sets | 64 |
| Replacement | LRU, 1 bit per set |
| Writes | None: the cache is read-only |
| Protection | 1 even-parity bit per data word and per tag |
| Cached region | QSPI flash only (`0x6000_0000` to `0x60FF_FFFF`) |

How the address is split:

| Bits | Field | Width | Use |
| --- | --- | --- | --- |
| \[31:11\] | tag | 21 | Compared with the stored tag |
| \[10:5\] | index | 6 | Selects one of 64 sets |
| \[4:2\] | word | 3 | Selects one of 8 words in the line |
| \[1:0\] | - | 2 | Always 0 |

Storage:

| Array | Size | Type |
| --- | --- | --- |
| Data, ways 0 and 1 | 2 x 512 words x 33 bits (32 data + 1 parity), address `{index, word}` | Synchronous SRAM |
| Tag, ways 0 and 1 | 2 x 64 entries x 22 bits (21 tag + 1 parity) | Synchronous SRAM |
| Valid bits | 2 x 64 | Flip-flops (cleared in 1 cycle) |
| LRU bits | 64; `lru[s]` = the way to replace next in set s | Flip-flops |

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i`, `rst_ni` | in | 1, 1 | Top level | Clock and reset |
| `ic_req` | in | 1 | B4 | Read request |
| `ic_addr` | in | 32 | B1 (`fa_addr`) | Word address |
| `ic_kill` | in | 1 | B4 | Drop owed answers |
| `icache_inv_i` | in | 1 | Top level | Invalidate all lines |
| `ic_gnt` | out | 1 | B4 | Request accepted |
| `ic_rvalid` | out | 1 | B4 | Answer valid |
| `ic_rdata` | out | 32 | B4 | Answer data |
| `ic_err` | out | 1 | B4 | Flash read error |
| `ic_busy` | out | 1 | B4 | Refill running |
| `qspi_req_o`, `qspi_addr_o` | out | 1, 32 | QSPI controller | Line request; address bits \[4:0\] = 0 |
| `qspi_gnt_i`, `qspi_rvalid_i`, `qspi_rdata_i`, `qspi_err_i` | in | 1, 1, 32, 1 | QSPI controller | Line data, 8 words in address order |

### Registers

| Register | Width | Holds |
| --- | --- | --- |
| `state` | 3 | IDLE, LOOKUP, REFILL\_REQ, REFILL or RESPOND |
| `req_addr` | 32 | Address of the request being served |
| `killed` | 1 | The request was killed: give no answer |
| `victim` | 1 | Way being refilled |
| `refill_cnt` | 3 | Words received so far in the refill |
| `refill_word` | 32 | Copy of the requested word, caught during the refill |
| `refill_err` | 1 | A flash error happened during the refill |
| `inv_pending` | 1 | An invalidate arrived during a refill; apply it at the end |

### How it works

1. **Look up.** The request’s index selects one set. Both ways’ tags and data are read at once.
2. **Hit.** If a valid way’s tag matches, that way’s word is the answer, in the next cycle. Back-to-back hits give one word per cycle.
3. **Miss.** Pick a victim way, request the whole 32-byte line from the QSPI controller, and write the 8 words into the victim way as they arrive. Keep a copy of the requested word.
4. **Answer.** After the 8th word, write the tag, mark the line valid, and give the requested word as the answer.

### State machine

| State | Outputs | Actions | Next state |
| --- | --- | --- | --- |
| IDLE | `ic_gnt = 1` | On `ic_req`: store `req_addr`, clear `killed`, read both tag and data arrays at the index | `ic_req` ? LOOKUP : IDLE |
| LOOKUP | `ic_gnt = hit` | Compare both tags. On a hit: answer and update LRU; a new request may be accepted in the same cycle | Hit: `ic_req` ? LOOKUP : IDLE. Miss: REFILL\_REQ |
| REFILL\_REQ | `ic_gnt = 0`, `ic_busy = 1`, `qspi_req_o = 1`, `qspi_addr_o = {req_addr[31:5], 5'b0}` | Clear `valid[victim][index]` | `qspi_gnt_i` ? REFILL : REFILL\_REQ |
| REFILL | `ic_gnt = 0`, `ic_busy = 1` | On each `qspi_rvalid_i`: write the word and its parity; if it is the requested word, copy it to `refill_word`; record any error; count. After word 8: write the tag, set `valid = ~refill_err & ~inv_pending`, set `lru[index] = ~victim` | After word 8: RESPOND |
| RESPOND | `ic_gnt = 0`, `ic_busy = 1`, `ic_rvalid = ~killed`, `ic_rdata = refill_word`, `ic_err = refill_err` | If `inv_pending`: clear all valid bits and `inv_pending` | IDLE |

### Logic

```
hit_w     = valid[w][index] & (tag_w == req_addr[31:11]) & tag_parity_ok_w;  // w = 0, 1
hit       = (hit_0 | hit_1) & data_parity_ok(hit way);
ic_rdata  = hit_0 ? data_0 : data_1;
ic_rvalid = hit & ~killed & ~ic_kill;
lru[index] <= hit ? ~hit_way : lru[index];
```

Victim on a miss: an invalid way first (way 0 before way 1); if both are valid, `lru[index]`. A parity error in the hit way turns the hit into a miss: that way is invalidated and refilled from flash. A parity error never reaches the pipeline, because flash always holds a clean copy.

### Control events

| Event | What B6 does |
| --- | --- |
| Reset | `state` = IDLE; all valid and LRU bits clear |
| `ic_kill` in LOOKUP | No answer. On a miss the refill still runs to fill the line, but RESPOND gives no answer |
| `ic_kill` during a refill | `killed` is set; the refill completes; no answer |
| `icache_inv_i` in IDLE or LOOKUP | All valid bits clear at the end of the cycle |
| `icache_inv_i` during a refill | `inv_pending` is set; the line being filled is not marked valid; all valid bits clear in RESPOND |
| Stall (`if_stall_i`) | No effect |

### Timing and cost

| Case | Cycles from acceptance to answer |
| --- | --- |
| Hit | 1 (back-to-back hits: one word per cycle) |
| Miss | 3 + the QSPI line time: about 160 cycles with QSPI at 50 MHz in quad mode (about 80 SPI clocks per line) |
| Request while a killed refill finishes | Waits (`ic_gnt = 0`) until the refill ends |

Hardware: about 4.5 KB of SRAM, 192 flip-flops for valid and LRU bits, 2 tag comparators, parity logic and the controller.

## 11. B7 · Prefetch FIFO

**Job:** hold returned words (and fault entries) until the aligner has used both halves of each.

| Property | Value |
| --- | --- |
| Kind | 3-entry fall-through queue; each entry is 36 bits |
| Gets from | B4 (entries to push), B8 (pop), controller (redirect clears it) |
| Feeds | B8 (two oldest entries), B4 (`fifo_count`) |
| Timing | Adds no delay: when empty, an arriving word is visible to B8 in the same cycle |

![B7 prefetch FIFO: pointers and count, write control, three slots, two view muxes](img/fig08_b7.png)

Figure 8. B7 prefetch FIFO.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i`, `rst_ni` | in | 1, 1 | Top level | Clock and reset |
| `redirect_valid_i` | in | 1 | Top level | Clear all stored entries |
| `push_valid` | in | 1 | B4 | Write an entry this cycle |
| `push_data`, `push_flt`, `push_cause`, `push_vec` | in | 32, 1, 2, 1 | B4 | Entry contents |
| `fifo_pop` | in | 1 | B8 | Remove the oldest entry |
| `fifo_count` | out | 2 | B4 | Stored entries, 0 to 3 |
| `e0_valid`, `e0_data`, `e0_flt`, `e0_cause`, `e0_vec` | out | 1, 32, 1, 2, 1 | B8 | Oldest visible entry |
| `e1_valid`, `e1_data`, `e1_flt`, `e1_cause`, `e1_vec` | out | 1, 32, 1, 2, 1 | B8 | Second-oldest visible entry |

### Registers

| Register | Width | Reset value | Holds |
| --- | --- | --- | --- |
| `mem[0..2]` | 3 x 36 | - | Entries: `{data[31:0], flt, cause[1:0], vec}` |
| `rd_ptr` | 2 | 0 | Slot of the oldest entry (counts 0, 1, 2, 0, ...) |
| `wr_ptr` | 2 | 0 | Slot for the next write |
| `count` | 2 | 0 | Stored entries |

### How it works

B8 always sees the two oldest entries, `e0` and `e1`. If too few entries are stored, the word arriving this cycle fills the gap, so a word can be used in the cycle it arrives.

| Stored entries (`count`) | `e0` shows | `e1` shows |
| --- | --- | --- |
| 0 | The word arriving now (valid if `push_valid`) | Nothing |
| 1 | Stored entry 1 | The word arriving now (valid if `push_valid`) |
| 2 or 3 | Stored entry 1 | Stored entry 2 |

At the end of each cycle:

1. **Pop.** If `fifo_pop = 1`, the oldest visible entry leaves. If that was the arriving word (count 0), it is simply never stored.
2. **Push.** Otherwise the arriving entry is written at `wr_ptr`.
3. **Count.** `count <= count + pushed - popped`.
4. **Clear.** On `redirect_valid_i`, every stored entry is dropped. `count` becomes 1 if a fault entry is pushed in the same cycle (the target address is illegal), else 0.

At most one push and one pop happen per cycle. B4 never pushes into a full FIFO; a push with `count = 3` and no pop is a design error and should be caught with an assertion.

### Control events

| Event | What B7 does |
| --- | --- |
| Reset | `count`, `rd_ptr`, `wr_ptr` clear |
| Redirect | Clear (step 4) |
| Stall (`if_stall_i`) | B8 does not pop, so arriving words are stored until the FIFO is full |

### Cost

108 flip-flops for the entries, 6 for pointers and count, and two 36-bit 4-input view muxes.

## 12. B8 · Aligner and PC register

**Job:** cut exactly one 16-bit or 32-bit instruction out of the two oldest FIFO words, at the PC, then move the PC on by 2 or 4.

| Property | Value |
| --- | --- |
| Kind | Combinational cutter plus the 32-bit `pc` register and a 1-bit stop flag |
| Gets from | B7 (`e0`, `e1`), B1 (interrupt-handler jump), controller (redirect, stall) |
| Feeds | B9 (raw instruction), B10 (instruction, PC, fault info), B7 (`fifo_pop`) |
| Throughput | One instruction per cycle for any mix of 16-bit and 32-bit instructions |

![B8 aligner and PC: halfword select, length check, case select, instruction assembly, fault info, advance logic, PC mux and register](img/fig09_b8.png)

Figure 9. B8 aligner and PC register.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i`, `rst_ni` | in | 1, 1 | Top level | Clock and reset |
| `boot_addr_i` | in | 32 | Top level | PC after reset |
| `redirect_valid_i`, `redirect_pc_i` | in | 1, 32 | Top level | Redirect |
| `int_redirect`, `int_redirect_pc` | in | 1, 32 | B1 | Jump to the interrupt handler read from the vector table |
| `if_stall_i` | in | 1 | Top level | ID cannot take an instruction |
| `e0_*`, `e1_*` | in | 36, 36 | B7 | Two oldest visible FIFO entries |
| `fifo_pop` | out | 1 | B7 | Remove the oldest entry |
| `pc` | out | 32 | B10 | Address of the delivered instruction |
| `al_valid` | out | 1 | B10 | An instruction (or a poisoned one) is ready |
| `al_instr` | out | 32 | B9, B10 | Raw instruction bits; \[31:16\] = 0 for a 16-bit one |
| `al_is_c` | out | 1 | B9, B10 | The instruction is 16-bit |
| `al_flt`, `al_cause`, `al_fault_addr`, `al_vec` | out | 1, 2, 32, 1 | B10 | Fetch-fault information |

### Registers

| Register | Width | Reset value | Holds |
| --- | --- | --- | --- |
| `pc` | 32 (bit 0 always 0) | `boot_addr_i` | Address of the next instruction to deliver |
| `al_stop` | 1 | 0 | A poisoned instruction was delivered; deliver nothing more until a redirect |

### How it works

1. **Find the first halfword.** `pc[1]` says whether the instruction starts in the lower or upper half of the oldest word.
2. **Find the length.** The two lowest bits of that halfword say the size: `11` means 32-bit, anything else means 16-bit.
3. **Cut it out.** A 16-bit instruction is one halfword. A 32-bit one is either one whole word, or the upper half of the oldest word plus the lower half of the next word (a split instruction).
4. **Advance.** When ID takes the instruction, the PC moves by 2 or 4, and the oldest word is popped once both of its halves are used.

### Logic

```
h0   = pc[1] ? e0_data[31:16] : e0_data[15:0];
is32 = (h0[1:0] == 2'b11);       // 11 = 32-bit, 00/01/10 = 16-bit
```

Encodings longer than 32 bits (`h0[4:0] = 11111`) are treated as 32-bit; ID reports them as illegal.

The eight cases:

| Case | When | `al_instr` | Pop | PC step | Notes |
| --- | --- | --- | --- | --- | --- |
| A | `e0_valid = 0`, or `al_stop = 1` | - | No | 0 | Bubble (`al_valid = 0`) |
| B | `e0_flt = 1` | 0 | Yes | - | Poisoned: cause and vec from `e0`, `al_fault_addr = pc` |
| C | `pc[1] = 0`, 32-bit | `e0_data[31:0]` | Yes | 4 | Whole word |
| D | `pc[1] = 0`, 16-bit | `{16'h0, e0_data[15:0]}` | No | 2 | The upper half stays for the next instruction |
| E | `pc[1] = 1`, 16-bit | `{16'h0, e0_data[31:16]}` | Yes | 2 | Upper half |
| F | `pc[1] = 1`, 32-bit, `e1_valid = 0` | - | No | 0 | Bubble: waiting for the second word |
| G | `pc[1] = 1`, 32-bit, `e1_flt = 1` | 0 | Yes | - | Poisoned: cause and vec from `e1`, `al_fault_addr = pc + 2` |
| H | `pc[1] = 1`, 32-bit, `e1` valid | `{e1_data[15:0], e0_data[31:16]}` | Yes | 4 | Split across two words |

`al_valid = 1` in cases B, C, D, E, G and H, unless a redirect (`redirect_valid_i` or `int_redirect`) arrives in the same cycle.

```
advance  = al_valid & ~if_stall_i & ~redirect_valid_i & ~int_redirect;
fifo_pop = advance & pop_for_case;

if      (redirect_valid_i) pc <= redirect_pc_i;
else if (int_redirect)     pc <= int_redirect_pc;
else if (advance)          pc <= pc + step;      // step = 2 or 4

al_stop <= (redirect_valid_i | int_redirect) ? 0 : (al_stop | (advance & al_flt));
```

### Control events

| Event | What B8 does |
| --- | --- |
| Reset | `pc` = `boot_addr_i`, `al_stop` = 0 |
| Redirect | `pc` = target; nothing delivered this cycle; `al_stop` clears |
| Stall (`if_stall_i`) | Nothing delivered or popped; `pc` holds |
| Poisoned instruction delivered | `al_stop` = 1 until the trap redirect |

### Timing and cost

- Sequential code runs at one instruction per cycle for any size mix, because each word brings 32 bits and an instruction never needs more than 32.
- Case F happens only right after a redirect to a 32-bit instruction at an address with `pc[1] = 1`, and costs 1 cycle. Compilers avoid it by aligning branch targets to 4 bytes (`-falign-labels=4`, `-falign-functions=4`).
- Hardware: 33 flip-flops, halfword muxes, the length check and a +2/+4 PC adder.

## 13. B9 · RVC expander

**Job:** turn each legal 16-bit compressed instruction into the 32-bit instruction it stands for, and flag the 16-bit encodings this core does not support.

| Property | Value |
| --- | --- |
| Kind | Combinational, no registers |
| Gets from | B8 (`al_instr`, `al_is_c`) |
| Feeds | B10 (`ex_instr`, `ex_illegal_c`) |
| Timing | On the IF response path; 32-bit instructions pass straight through |

![B9 RVC expander: input select, field extract, row decoder, register mapper, immediate builders, illegal detector, encoder, output mux](img/fig10_b9.png)

Figure 10. B9 RVC expander.

### Ports

| Signal | Dir | Width | Connects to | Meaning |
| --- | --- | --- | --- | --- |
| `al_instr` | in | 32 | B8 | Raw instruction; a 16-bit one is in bits \[15:0\] |
| `al_is_c` | in | 1 | B8 | 1 = expand, 0 = pass through |
| `ex_instr` | out | 32 | B10 | 32-bit instruction (`0x0000_0000` when illegal) |
| `ex_illegal_c` | out | 1 | B10 | The 16-bit encoding is illegal in this core |

### How it works

1. If the instruction is 32-bit, pass it through unchanged.
2. Otherwise pick the row of the table below from the quadrant (`inst[1:0]`) and `funct3` (`inst[15:13]`).
3. Pull the register numbers and immediate bits out of the 16-bit word, and place them in the 32-bit encoding given by that row.
4. If the row says the encoding is illegal, output 0 and raise `ex_illegal_c`.

```
if (!al_is_c) { ex_instr = al_instr; ex_illegal_c = 0; }
else          { decode al_instr[15:0] with the expansion table }
```

### Register fields

16-bit instructions use either a full 5-bit register number or a short 3-bit one that can only reach x8 to x15.

| Field | Bits | Register |
| --- | --- | --- |
| `rd` / `rs1` (full) | `inst[11:7]` | x0 to x31 |
| `rs2` (full) | `inst[6:2]` | x0 to x31 |
| `rd'` / `rs1'` (short) | `inst[9:7]` | x8 + value (x8 to x15) |
| `rs2'` / `rd'` (short, quadrant 0 and arithmetic) | `inst[4:2]` | x8 + value (x8 to x15) |

### Expansion table

The immediate column lists which instruction bits hold which immediate bits. `imm` is sign-extended and `uimm` is zero-extended.

| Quadrant `[1:0]` | `funct3` and extra condition | Name | 32-bit equivalent | Immediate bits | Illegal when |
| --- | --- | --- | --- | --- | --- |
| 00 | 000 | c.addi4spn | `addi rd', x2, uimm` | uimm\[5:4\] = inst\[12:11\], uimm\[9:6\] = inst\[10:7\], uimm\[2\] = inst\[6\], uimm\[3\] = inst\[5\] | uimm = 0 (includes `0x0000`) |
| 00 | 001 | c.fld | - | - | Always (no D extension) |
| 00 | 010 | c.lw | `lw rd', uimm(rs1')` | uimm\[5:3\] = inst\[12:10\], uimm\[2\] = inst\[6\], uimm\[6\] = inst\[5\] | Never |
| 00 | 011 | c.flw | - | - | Always (Zfinx has no float registers) |
| 00 | 100 | reserved | - | - | Always |
| 00 | 101 | c.fsd | - | - | Always |
| 00 | 110 | c.sw | `sw rs2', uimm(rs1')` | Same as c.lw | Never |
| 00 | 111 | c.fsw | - | - | Always (Zfinx) |
| 01 | 000 | c.addi (c.nop when rd = 0) | `addi rd, rd, imm` | imm\[5\] = inst\[12\], imm\[4:0\] = inst\[6:2\] | Never |
| 01 | 001 | c.jal | `jal x1, imm` | imm\[11\] = inst\[12\], imm\[4\] = inst\[11\], imm\[9:8\] = inst\[10:9\], imm\[10\] = inst\[8\], imm\[6\] = inst\[7\], imm\[7\] = inst\[6\], imm\[3:1\] = inst\[5:3\], imm\[5\] = inst\[2\] | Never |
| 01 | 010 | c.li | `addi rd, x0, imm` | Same as c.addi | Never |
| 01 | 011, rd = 2 | c.addi16sp | `addi x2, x2, imm` | imm\[9\] = inst\[12\], imm\[4\] = inst\[6\], imm\[6\] = inst\[5\], imm\[8:7\] = inst\[4:3\], imm\[5\] = inst\[2\] | imm = 0 |
| 01 | 011, rd != 2 | c.lui | `lui rd, imm[17:12]` | imm\[17\] = inst\[12\], imm\[16:12\] = inst\[6:2\] | imm = 0 |
| 01 | 100, inst\[11:10\] = 00 | c.srli | `srli rd', rd', shamt` | shamt\[5\] = inst\[12\], shamt\[4:0\] = inst\[6:2\] | inst\[12\] = 1 |
| 01 | 100, inst\[11:10\] = 01 | c.srai | `srai rd', rd', shamt` | Same as c.srli | inst\[12\] = 1 |
| 01 | 100, inst\[11:10\] = 10 | c.andi | `andi rd', rd', imm` | Same as c.addi | Never |
| 01 | 100, inst\[11:10\] = 11, inst\[12\] = 0, inst\[6:5\] = 00 | c.sub | `sub rd', rd', rs2'` | - | Never |
| 01 | same, inst\[6:5\] = 01 | c.xor | `xor rd', rd', rs2'` | - | Never |
| 01 | same, inst\[6:5\] = 10 | c.or | `or rd', rd', rs2'` | - | Never |
| 01 | same, inst\[6:5\] = 11 | c.and | `and rd', rd', rs2'` | - | Never |
| 01 | 100, inst\[11:10\] = 11, inst\[12\] = 1 | reserved (RV64 only) | - | - | Always |
| 01 | 101 | c.j | `jal x0, imm` | Same as c.jal | Never |
| 01 | 110 | c.beqz | `beq rs1', x0, imm` | imm\[8\] = inst\[12\], imm\[4:3\] = inst\[11:10\], imm\[7:6\] = inst\[6:5\], imm\[2:1\] = inst\[4:3\], imm\[5\] = inst\[2\] | Never |
| 01 | 111 | c.bnez | `bne rs1', x0, imm` | Same as c.beqz | Never |
| 10 | 000 | c.slli | `slli rd, rd, shamt` | Same as c.srli | inst\[12\] = 1 |
| 10 | 001 | c.fldsp | - | - | Always |
| 10 | 010 | c.lwsp | `lw rd, uimm(x2)` | uimm\[5\] = inst\[12\], uimm\[4:2\] = inst\[6:4\], uimm\[7:6\] = inst\[3:2\] | rd = 0 |
| 10 | 011 | c.flwsp | - | - | Always (Zfinx) |
| 10 | 100, inst\[12\] = 0, rs2 = 0 | c.jr | `jalr x0, 0(rs1)` | - | rs1 = 0 |
| 10 | 100, inst\[12\] = 0, rs2 != 0 | c.mv | `add rd, x0, rs2` | - | Never |
| 10 | 100, inst\[12\] = 1, rs1 = 0, rs2 = 0 | c.ebreak | `ebreak` | - | Never |
| 10 | 100, inst\[12\] = 1, rs1 != 0, rs2 = 0 | c.jalr | `jalr x1, 0(rs1)` | - | Never |
| 10 | 100, inst\[12\] = 1, rs2 != 0 | c.add | `add rd, rd, rs2` | - | Never |
| 10 | 101 | c.fsdsp | - | - | Always |
| 10 | 110 | c.swsp | `sw rs2, uimm(x2)` | uimm\[5:2\] = inst\[12:9\], uimm\[7:6\] = inst\[8:7\] | Never |
| 10 | 111 | c.fswsp | - | - | Always (Zfinx) |

Encodings with rd = 0 that are not marked illegal (for example `c.li x0`) are HINTs. They expand normally and do nothing.

**Example:** `c.addi x1, 1` = `0x0085` = `000 0 00001 00001 01`: quadrant 01, funct3 000, rd = x1, imm = 1. Output: `addi x1, x1, 1` = `0x0010_8093`.

### Control events, timing and cost

- No state, so reset, stall and redirect have no effect.
- ID still checks `ex_instr` with its own illegal-instruction decoder; `ex_illegal_c` covers only encodings that exist in 16-bit form.
- Hardware: about 30 decode terms and the field muxes for the 32-bit output.

## 14. B10 · IF/ID register

**Job:** hold the finished instruction for ID: load a new one when ID can take it, hold during a stall, and become a bubble on a redirect.

| Property | Value |
| --- | --- |
| Kind | 135-bit pipeline register |
| Gets from | B8 (PC, raw instruction, fault info), B9 (expanded instruction), controller (redirect, stall) |
| Feeds | ID (all `id_*_o` ports) |
| Timing | Loads at the end of every cycle without a stall |

![B10 IF/ID register: load control and the 135-bit register with its ten output fields](img/fig11_b10.png)

Figure 11. B10 IF/ID register.

### Fields

| Field | Width | Loaded from | Output port |
| --- | --- | --- | --- |
| `valid` | 1 | `al_valid` | `id_valid_o` |
| `pc` | 32 | `pc` (B8) | `id_pc_o` |
| `instr` | 32 | `ex_instr` (B9) | `id_instr_o` |
| `instr_raw` | 32 | `al_instr` (B8) | `id_instr_raw_o` |
| `is_compressed` | 1 | `al_is_c` | `id_is_compressed_o` |
| `illegal_c` | 1 | `ex_illegal_c & al_is_c & ~al_flt` | `id_illegal_c_o` |
| `fetch_fault` | 1 | `al_flt` | `id_fetch_fault_o` |
| `fault_cause` | 2 | `al_cause` | `id_fault_cause_o` |
| `fault_addr` | 32 | `al_fault_addr` | `id_fault_addr_o` |
| `vec` | 1 | `al_vec` | `id_vec_o` |

### Load rule

```
if      (!rst_ni)                         valid <= 0;
else if (redirect_valid_i | int_redirect) valid <= 0;          // flush
else if (if_stall_i)                      /* hold every field */;
else                                      { valid <= al_valid; load all fields; }
```

A redirect wins over a stall in the same cycle. When `valid = 0` the other fields mean nothing and ID must ignore them.

### What ID must do with each flag

| Flag | Meaning for ID |
| --- | --- |
| `id_valid_o = 0` | Bubble: decode nothing, raise no exception |
| `id_fetch_fault_o = 1` | Poisoned: treat as a no-op that carries an instruction access fault (`mcause` = 1, `mtval` = `id_fault_addr_o`) to commit. The instruction fields mean nothing |
| `id_illegal_c_o = 1` | Raise an illegal-instruction exception at commit, with `mtval` = `id_instr_raw_o` |
| `id_is_compressed_o = 1` | The next PC and the JAL/JALR link address are `id_pc_o + 2` |
| `id_vec_o = 1` | The fault happened on a CLIC vector-table read; WB sets the CLIC status bit for it |

## 15. Control events

IF reacts to five control events. When several arrive in the same cycle the priority is: reset, then redirect, then interrupt-handler jump, then stall, then normal fetching. B2, B3, B5 and B9 hold no state and are not affected.

| Event | Purpose | B1 | B4 | B6 | B7 | B8 | B10 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Reset (`rst_ni = 0`) | Start from a known state | `fetch_addr` = `boot_addr_i` | Registers clear | Valid and LRU bits clear | Empty | `pc` = `boot_addr_i` | Bubble |
| Redirect (`redirect_valid_i`) | Drop the wrong path, fetch from the target | Target goes to memory this cycle | Kill both memories, drop the arriving answer | Killed request gets no answer | Cleared | `pc` = target | Bubble |
| Stall (`if_stall_i`) | Keep the instruction ID could not take | Continues | Continues while the FIFO has room | Continues | Fills up | No pop, `pc` holds | Holds |
| Invalidate (`icache_inv_i`, always with a redirect) | Forget stale copies of code | As redirect | As redirect | All valid bits clear (at refill end if refilling) | As redirect | As redirect | As redirect |
| Sleep (`fetch_enable_i = 0`) | Save power after `wfi` | Holds | No new requests; `if_idle_o` rises when nothing is in flight | Finishes a running refill | Keeps entries | Keeps delivering stored instructions | Normal |

### Taken branch

1. Cycle N: EX raises `redirect_valid_i` with the target.
2. Cycle N: IF flushes B7, B8 and B10 and requests the target word.
3. Cycle N+1: the word arrives and the instruction is loaded into IF/ID.
4. Cycle N+2: the target instruction is in ID. Cost: 2 cycles.

### fence.i

1. Software has written new code (into the ITCM through the load/store unit, or into flash).
2. In the cycle `fence.i` leaves EX, the controller raises `redirect_valid_i` with the PC of `fence.i` + 4, and `icache_inv_i` in the same cycle. (`fence.i` has no 16-bit form, so the step is always 4.)
3. IF flushes everything it holds and B6 clears all valid bits, so every later instruction is fetched again from memory.

### Vectored interrupt (CLIC)

1. Cycle N: the controller raises `redirect_valid_i` and `redirect_vec_i`, one cycle after WB has updated the CSRs; `redirect_pc_i` is the address of the vector-table entry. IF requests that word; B2 and B3 check it like any fetch.
2. Cycle N+1: the word arrives. B4 sends it to B1 instead of the FIFO.
3. Cycle N+2: B1 raises `int_redirect` and requests the handler address. B8 loads it into `pc`.
4. Cycle N+3: the first handler instruction is loaded into IF/ID; in cycle N+4 it is in ID.
5. If the table read fails, a poisoned instruction with `id_vec_o = 1` goes to ID instead.

### WFI sleep and wake-up

1. After `wfi` commits, the pipeline controller drops `fetch_enable_i`.
2. B4 sends no new requests; answers already in flight are stored.
3. When `if_idle_o = 1` and EX is idle, the controller raises `core_sleep` and the core clock may stop.
4. On wake-up the clock restarts, `fetch_enable_i` rises, and the controller redirects IF to the handler (or to the instruction after `wfi`).

### Stall from ID

| Cycle | `if_stall_i` | B10 | `pc` | B8 | B7 | B4 |
| --- | --- | --- | --- | --- | --- | --- |
| N | 1 | Holds the same instruction | Holds | No pop | Arriving word stored | Requests while `fifo_count + outstanding < 3` |
| N+1 | 0 | Loads the next instruction | Advances | Delivers | Drains | Continues |

No instruction is lost or repeated, and the FIFO is full when the stall ends.

### PMP or privilege change

A write to a PMP CSR, a trap entry or an `mret` is always followed by a redirect one cycle later, so every word fetched afterwards is checked with the new rules (section 7).

## 16. Faults

IF never takes a trap itself. A failed fetch becomes a poisoned instruction that travels down the pipeline. WB raises the exception only when it reaches commit, and only if no older instruction redirected the pipeline first. This keeps exceptions precise, and a fault on a wrong path simply disappears.

### Fault causes

| `fault_cause` | Name | Found by | When | `mcause` | `mtval` |
| --- | --- | --- | --- | --- | --- |
| `00` | PMP denied | B3 | Request cycle; memory is never accessed | 1 (instruction access fault) | `id_fault_addr_o` |
| `01` | No instruction memory | B2 | Request cycle; memory is never accessed | 1 | `id_fault_addr_o` |
| `10` | ITCM uncorrectable ECC error | ITCM wrapper (`itcm_err_i`) | Answer cycle | 1 | `id_fault_addr_o` |
| `11` | Flash read error | QSPI controller through B6 (`ic_err`) | Answer cycle | 1 | `id_fault_addr_o` |

The 2-bit cause is for diagnosis and the fault-collection unit; the architectural `mcause` is 1 in every case.

### Other fetch-related exceptions

| Exception | Source | Handling |
| --- | --- | --- |
| Illegal compressed instruction | B9 (`id_illegal_c_o`) | ID/WB raise `mcause` = 2 with `mtval` = `id_instr_raw_o` |
| Misaligned instruction address (`mcause` = 0) | - | Never raised: with the C extension instructions only need 2-byte alignment, branch and JAL offsets are even, and JALR clears bit 0 |
| Fault on a CLIC vector-table read | B4, B8 (`id_vec_o = 1`) | WB raises the instruction access fault and records that it came from a table read |

### Fault rules

1. A fault entry takes the place of the word in the FIFO, in request order.
2. After a fault entry, B4 sends no more requests (`fault_stop`) and B8 delivers nothing after the poisoned instruction (`al_stop`), until the next redirect.
3. If only the second word of a split 32-bit instruction faults, `id_fault_addr_o` = `pc + 2` and `id_pc_o` = `pc`.
4. A poisoned instruction on a wrong path is flushed by the redirect like any other and leaves no trace.
5. An address denied by B2 or B3 is never sent to any memory, so a wrong-path fetch cannot touch a peripheral.

### Example: PMP fault in U-mode

Region 0 is NAPOT `0x1000_0000` to `0x1000_7FFF` with X = 1. A task in U-mode executes `jalr` to `0x1000_8000`.

1. Cycle N: EX redirects to `0x1000_8000`. B2 says ITCM; B3 finds no matching region in U-mode, so `pmp_allow = 0`.
2. B4 sends no request. It pushes a fault entry with cause `00` and sets `fault_stop`.
3. Cycle N+1: B8 sees the fault entry (case B) and delivers a poisoned instruction with `pc` = `fault_addr` = `0x1000_8000`.
4. The instruction passes ID, EX and MEM doing nothing. WB raises an instruction access fault: `mcause` = 1, `mepc` = `mtval` = `0x1000_8000`, and the mode becomes M.
5. One cycle later the controller redirects IF to the trap handler; `fault_stop` and `al_stop` clear and fetching resumes.

## 17. Timing and performance

IF delivers one instruction per cycle from the ITCM or from I-cache hits at 100 MHz. A taken branch costs 2 cycles; anything slower comes from memory.

### Latencies

| Situation | Cost |
| --- | --- |
| Sequential code, ITCM or I-cache hit, any mix of 16/32-bit | 1 instruction per cycle |
| Reset release to first instruction in ID | 3 cycles from the boot ROM or ITCM; the first fetch from flash is an I-cache miss |
| Taken branch, JAL or JALR (resolved in EX) | 2 cycles |
| Taken branch to a 32-bit instruction at `pc[1] = 1` | 3 cycles |
| Trap or `mret` | 2 cycles from redirect to the first handler instruction in ID |
| Vectored interrupt (CLIC, table in the ITCM) | 4 cycles from redirect to the first handler instruction in ID |
| ITCM port used by the load/store unit | +1 cycle per conflict |
| ITCM single-bit ECC correction | 0 extra cycles |
| I-cache miss | About 163 cycles (3 + about 160 for the QSPI line at 50 MHz, quad mode) |

### Critical timing path

`redirect_pc_i` (from the EX adder) → B1 mux → `fa_addr` → B3 (8 comparators and priority encoder) → B4 (`issue`) → `itcm_req_o` and the ITCM address setup, all in one 10 ns cycle. If synthesis shows this path fails, register the redirect target; the taken-branch cost then rises to 3 cycles.

### Response path

ITCM read and ECC correction → `itcm_rdata_i` (or `ic_rdata`) → B4 answer mux → B7 view mux → B8 aligner mux → B9 expander → B10 register, in one cycle. If synthesis shows this path fails, the fallback is to correct single-bit errors one cycle later, in the ITCM and the DTCM together.

### Hardware summary

| Block | Storage | Main logic |
| --- | --- | --- |
| B1 | 66 flip-flops | 3-input 30-bit mux, 30-bit incrementer |
| B2 | - | 3 equality comparators |
| B3 | - | 8 TOR comparators, 8 NAPOT/NA4 comparators, priority encoder |
| B4 | 5 flip-flops | Room check, answer mux |
| B5 | - | Wiring only |
| B6 | About 4.5 KB SRAM, 192 flip-flops plus controller registers | 2 tag comparators, parity, refill controller |
| B7 | 114 flip-flops | 2 view muxes |
| B8 | 33 flip-flops | Halfword muxes, length check, +2/+4 PC adder |
| B9 | - | Expansion logic |
| B10 | 135 flip-flops | Load enable |

## 18. More examples

### I-cache miss

The PC is `0x6000_0104` and the I-cache is empty.

1. Cycle N: B2 says flash and B3 allows (M-mode). B6 accepts the request and reads set 8 (`(0x104 >> 5) & 0x3F`). The tag is `0xC0000` (`0x6000_0104 >> 11`).
2. Cycle N+1: both ways of set 8 are invalid, so the lookup misses. B6 moves to REFILL\_REQ and raises `ic_busy`. No answer arrives, so B8 delivers bubbles.
3. B6 requests line `0x6000_0100` from the QSPI controller and writes the 8 words into way 0 as they arrive, copying word 1 (address `0x...104`) to `refill_word`.
4. After word 8 it writes the tag, sets the valid bit, sets `lru[8] = 1`, and answers in RESPOND.
5. The next requests (`0x...108` to `0x...11C`) hit and arrive one per cycle.

### Reset and boot from the boot ROM

1. While `rst_ni = 0`: `fetch_addr` = `pc` = `0x0001_0000`, B7 is empty, B10 holds a bubble, all I-cache valid bits are 0. The core is in M-mode with all PMP regions OFF.
2. First cycle after release: request `0x0001_0000` from the boot ROM through B5; the word arrives one cycle later.
3. The boot code reads the firmware image from flash through the load/store unit and checks it (secure boot). A bad image is refused.
4. It copies time-critical code into the ITCM through the load/store unit, executes `fence.i`, and jumps to the firmware in the ITCM or in flash.

## 19. What IF needs from the other stages

Each item needs its owner’s agreement before the interface is frozen.

| Owner | Stage or block | IF needs | IF provides |
| --- | --- | --- | --- |
| Islam | ID | Load-use stall forwarded to `if_stall_i`; agreement to the rules in section 14 | IF/ID fields, `id_illegal_c_o`, poisoned instructions |
| Menna | EX | Branch, JAL and JALR target and taken flag in the same cycle (`redirect_pc_i`); stall while MUL/DIV/FPU is busy | 2-cycle taken-branch cost |
| Mohamed | MEM | ITCM port arbitration with load/store unit priority (section 9, R2); stall while waiting for data memory | IF never writes the ITCM |
| Toqa | WB and CSR file | Trap, `mret` and interrupt targets, sent through the pipeline controller; `priv_mode_i`, `pmpcfg_i`, `pmpaddr_i` | Fault cause and address for `mcause`/`mtval`; `id_vec_o` for vector-table faults |
| Mohamed | [Pipeline controller](../pipeline-controller/pipeline_controller.md) | Merges stall and redirect requests and applies the priority of section 15; redirects one cycle after a privilege or PMP update; drives `fetch_enable_i` for WFI sleep | `if_idle_o`, `if_pc_o` |
| To be assigned | ITCM wrapper and boot ROM | Requirements R1 to R10 (section 9) | - |
| To be assigned | QSPI controller | 8-word line reads on the refill port; arbitration with the load/store unit, which reads flash over AHB-Lite | Line requests only, never writes |
| To be assigned | Clock gate cell | Stops the core clock when the controller raises `core_sleep` (controller spec, open item 2) | - |

Open points:

1. Who owns the memory map. (The pipeline controller is owned by Mohamed since 2026-12-21.)
2. Which CLIC version to adopt, to confirm how a vector-table fault is reported (section 16).
3. Synthesis check of the redirect timing path (section 17).

## 20. Glossary

| Term | Meaning |
| --- | --- |
| Aligner | B8: cuts one instruction out of the word stream |
| Bubble | An empty pipeline slot (`valid = 0`) |
| CLIC | Core-Local Interrupt Controller; supports priorities and vectored handlers |
| CSR | Control and Status Register, accessed with `csrr`/`csrw` |
| ECC, SECDED | Error-correcting code; Single Error Correct, Double Error Detect (7 check bits per 32-bit word) |
| Fall-through FIFO | A queue whose arriving entry can be used in the same cycle when the queue is empty |
| Fault entry | A FIFO entry that stands for a failed fetch |
| `fence.i` | Instruction that makes IF discard every copy of instructions it holds |
| Fetch address | Word address of the next memory request (`fetch_addr`, `fa_addr`); always word-aligned |
| Flush | Throwing away wrong-path instructions |
| Halfword, word | 16 bits, 32 bits |
| Handshake | The `req`/`gnt`/`rvalid` signals that agree a memory transfer happened |
| I-cache | B6: small cache holding copies of flash code |
| In flight | Accepted by a memory, answer not yet returned |
| Boot ROM | Read-only memory with the first code the core runs; it checks the firmware (secure boot) |
| ITCM | Instruction Tightly Coupled Memory: 128 KB on-chip SRAM, 1-cycle access |
| Kill | Tells a memory to give no answers for requests accepted earlier |
| LRU | Least Recently Used replacement |
| M-mode, U-mode | Machine mode (full rights), User mode (limited rights) |
| `mcause`, `mepc`, `mtval` | CSRs written on a trap: cause, PC of the trapping instruction, extra information |
| NAPOT, NA4, TOR | PMP address-matching modes (section 7) |
| PC | Address of the instruction being handed to ID |
| PMP | Physical Memory Protection: CSR-programmed address ranges with R/W/X permissions |
| Poisoned instruction | An instruction slot marked as a failed fetch; it does nothing and traps only at commit |
| QSPI | Quad SPI: 4-wire serial link to the external flash |
| Redirect | Command to continue fetching at a new address |
| RVC | The RISC-V compressed (16-bit) instruction format, Zca subset |
| Split instruction | A 32-bit instruction whose halves are in two different words |
| Stall | Holding pipeline contents for another cycle |
| Wrong path | Instructions fetched after a branch or trap that redirected the pipeline |
| XIP | Execute in place: running code directly from flash |
| Zfinx | Floating-point instructions that use the integer registers; there are no float registers |

## Appendix A. IF stage ports

IF has 38 ports in seven groups. The block sections show which of their signals connect to these.

### Clock, reset and configuration

| Port | Dir | Width | Source | Meaning |
| --- | --- | --- | --- | --- |
| `clk_i` | in | 1 | Clock generator | Core clock, 100 MHz target |
| `rst_ni` | in | 1 | Reset generator | Reset, active low. Asserted asynchronously, released synchronously |
| `boot_addr_i` | in | 32 | Tied at integration | First instruction address after reset. Bits \[1:0\] must be 0. Default `0x0001_0000` (boot ROM) |

### From the pipeline controller

| Port | Dir | Width | Raised by | Meaning |
| --- | --- | --- | --- | --- |
| `redirect_valid_i` | in | 1 | Controller, for EX (taken branch, JAL, JALR, same cycle), WB (trap, interrupt, `mret`, one cycle after the CSR update), `fence.i` and PMP CSR writes | Fetch must continue at `redirect_pc_i`. Everything IF holds is wrong-path and is flushed in the same cycle |
| `redirect_pc_i` | in | 32 | Same as above | New PC. Bit 0 is always 0 |
| `redirect_vec_i` | in | 1 | Controller, for a CLIC vectored interrupt | Only with `redirect_valid_i`. `redirect_pc_i` is a vector-table entry address; IF reads it and jumps to the address stored there |
| `if_stall_i` | in | 1 | ID (load-use hazard), EX (MUL/DIV/FPU busy), the load/store unit (waiting for data memory) | ID cannot take a new instruction. IF/ID and the PC hold |
| `icache_inv_i` | in | 1 | Controller, on `fence.i` | Invalidate every I-cache line. Always arrives with a redirect to the `fence.i` PC + 4 |
| `fetch_enable_i` | in | 1 | Pipeline controller (WFI sleep) | 0 = send no new requests. 1 = normal fetching |

### To the pipeline controller

| Port | Dir | Width | Sink | Meaning |
| --- | --- | --- | --- | --- |
| `if_idle_o` | out | 1 | Pipeline controller | No request in flight and no I-cache refill running. The IF clock may be stopped |
| `if_pc_o` | out | 32 | Pipeline controller | The `pc` register of B8. Used as `mepc` when an interrupt arrives and ID and EX are empty |

### From the CSR file (WB)

| Port | Dir | Width | Source | Meaning |
| --- | --- | --- | --- | --- |
| `priv_mode_i` | in | 2 | CSR file | Current privilege mode: `11` = M, `00` = U |
| `pmpcfg_i` | in | 64 | CSR file | Eight 8-bit PMP region configurations; region i is bits \[8i+7:8i\] |
| `pmpaddr_i` | in | 256 | CSR file | Eight 32-bit PMP addresses; region i is bits \[32i+31:32i\] |

### To ID (outputs of the IF/ID register)

| Port | Dir | Width | Sink | Meaning |
| --- | --- | --- | --- | --- |
| `id_valid_o` | out | 1 | ID | 1 = the fields below hold an instruction; 0 = bubble |
| `id_pc_o` | out | 32 | ID | Address of the instruction |
| `id_instr_o` | out | 32 | ID | Instruction, already expanded to 32 bits |
| `id_instr_raw_o` | out | 32 | ID | Instruction bits as fetched; \[31:16\] = 0 for a 16-bit instruction. Used for `mtval` on an illegal instruction |
| `id_is_compressed_o` | out | 1 | ID | The instruction was 16-bit: next PC and link address are PC + 2 |
| `id_illegal_c_o` | out | 1 | ID | The 16-bit encoding is illegal in this core |
| `id_fetch_fault_o` | out | 1 | ID | Poisoned instruction: the fetch failed. It must do nothing and raise an instruction access fault at commit |
| `id_fault_cause_o` | out | 2 | ID | Why the fetch failed (section 16) |
| `id_fault_addr_o` | out | 32 | ID | Address that faulted; goes to `mtval` |
| `id_vec_o` | out | 1 | ID | The fault happened while reading the CLIC vector table |

### ITCM port

| Port | Dir | Width | Peer | Meaning |
| --- | --- | --- | --- | --- |
| `itcm_req_o` | out | 1 | ITCM | Read request (ITCM or boot ROM) |
| `itcm_addr_o` | out | 15 | ITCM | Word index, equal to `fa_addr[16:2]` |
| `itcm_rom_sel_o` | out | 1 | ITCM | 1 = boot ROM, 0 = ITCM |
| `itcm_kill_o` | out | 1 | ITCM | Drop every owed answer |
| `itcm_gnt_i` | in | 1 | ITCM | Request accepted this cycle. 0 when the load/store unit uses the port |
| `itcm_rvalid_i` | in | 1 | ITCM | `itcm_rdata_i` is the answer to the oldest accepted request |
| `itcm_rdata_i` | in | 32 | ITCM | Read data, already corrected by ECC |
| `itcm_err_i` | in | 1 | ITCM | Uncorrectable ECC error |

### QSPI refill port (from the I-cache)

| Port | Dir | Width | Peer | Meaning |
| --- | --- | --- | --- | --- |
| `qspi_req_o` | out | 1 | QSPI controller | Request one 32-byte line |
| `qspi_addr_o` | out | 32 | QSPI controller | Line address; bits \[4:0\] are 0 |
| `qspi_gnt_i` | in | 1 | QSPI controller | Line request accepted |
| `qspi_rvalid_i` | in | 1 | QSPI controller | One word of the line is on `qspi_rdata_i`. Eight words arrive, in address order |
| `qspi_rdata_i` | in | 32 | QSPI controller | Line data |
| `qspi_err_i` | in | 1 | QSPI controller | The flash read failed for this word |

## Appendix B. Wires between blocks

| Net | Width | From | To | Meaning |
| --- | --- | --- | --- | --- |
| `fa_addr` | 32 | B1 | B2, B3, B4, B5, B6 | Word address requested this cycle; bits \[1:0\] are always 0 |
| `req_accept` | 1 | B4 | B1 | The request for `fa_addr` was accepted this cycle |
| `vec_resp_valid` | 1 | B4 | B1 | The vector-table word for an interrupt has arrived |
| `resp_data` | 32 | B4 | B1, B7 | Data of the arriving memory answer |
| `int_redirect` | 1 | B1 | B4, B8 | Jump to the handler address read from the vector table |
| `int_redirect_pc` | 32 | B1 | B8 | Handler address, bit 0 cleared |
| `vec_wait` | 1 | B1 | B4 | A vector-table read is in progress |
| `dec_rom` | 1 | B2 | B4, B5 | `fa_addr` is in the boot ROM range |
| `dec_itcm` | 1 | B2 | B4 | `fa_addr` is in the ITCM range |
| `dec_flash` | 1 | B2 | B4 | `fa_addr` is in the flash range |
| `pmp_allow` | 1 | B3 | B4 | PMP allows execution at `fa_addr` |
| `ic_req` | 1 | B4 | B6 | Request to the I-cache |
| `ic_gnt` | 1 | B6 | B4 | The I-cache accepted the request this cycle |
| `ic_kill` | 1 | B4 | B6 | Drop every owed answer |
| `ic_rvalid` | 1 | B6 | B4 | I-cache answer valid this cycle |
| `ic_rdata` | 32 | B6 | B4 | I-cache answer data |
| `ic_err` | 1 | B6 | B4 | The answer is a flash read error |
| `ic_busy` | 1 | B6 | B4 | A refill is running (also after a kill) |
| `push_valid` | 1 | B4 | B7 | Write one entry into the FIFO |
| `push_data` | 32 | B4 | B7 | Word to write (0 for a fault entry) |
| `push_flt` | 1 | B4 | B7 | The entry is a fault entry |
| `push_cause` | 2 | B4 | B7 | Fault cause (section 16) |
| `push_vec` | 1 | B4 | B7 | The fault entry comes from a vector-table read |
| `fifo_count` | 2 | B7 | B4 | Stored entries, 0 to 3 |
| `e0_*`, `e1_*` | 36 each | B7 | B8 | Oldest and second-oldest entries: `valid`, `data[31:0]`, `flt`, `cause[1:0]`, `vec` |
| `fifo_pop` | 1 | B8 | B7 | Remove the oldest entry at the end of this cycle |
| `pc` | 32 | B8 | B10 | Address of the instruction being delivered |
| `al_valid` | 1 | B8 | B10 | The aligner has a complete (or poisoned) instruction |
| `al_instr` | 32 | B8 | B9, B10 | Raw instruction bits; \[31:16\] = 0 for a 16-bit instruction |
| `al_is_c` | 1 | B8 | B9, B10 | The instruction is 16-bit |
| `al_flt` | 1 | B8 | B10 | The instruction is poisoned |
| `al_cause` | 2 | B8 | B10 | Fault cause |
| `al_fault_addr` | 32 | B8 | B10 | Address that faulted (`pc` or `pc + 2`) |
| `al_vec` | 1 | B8 | B10 | The fault came from a vector-table read |
| `ex_instr` | 32 | B9 | B10 | Expanded 32-bit instruction |
| `ex_illegal_c` | 1 | B9 | B10 | The 16-bit encoding is illegal in this core |
