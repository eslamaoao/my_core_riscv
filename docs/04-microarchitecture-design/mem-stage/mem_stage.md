# MEM Stage (Load/Store Unit): Block Design Specification

```
Title: MEM Stage / Load-Store Unit (LSU) Block Specification
Document ID: DOC-11-MEM
Version: 0.4
Status: Draft (written section by section)
Owner: Mohamed Emadeldin (MEM stage owner)
Reviewers: TBD
Approver: TBD
Applies to: RV-RT core, baseline v0 (RV32IMAC + Zfinx + Zicsr + Zifencei, M+U modes, 5-stage in-order pipeline)
Last updated: 2026-12-18
Related documents: ADR-003 (pipeline), ADR-004 (privilege and PMP), ADR-007 (memory), ADR-008 (bus),
                   ADR-009 (safety island), DOC-11-ID (ID stage spec), DOC-08 (interfaces.md), img/mem_stage_uarch.drawio
```

## Words and short forms used in this document

Every short form is also spelled out the first time it appears in the text.

| Short form | Stands for | What it means here |
|---|---|---|
| MEM | Memory stage | The 4th of our 5 pipeline stages. Loads and stores happen here. |
| LSU | Load/Store Unit | The logic inside the MEM stage that does loads and stores. |
| IF, ID, EX, WB | Instruction Fetch, Instruction Decode, Execute, Write Back | The other 4 pipeline stages. |
| EX/MEM, MEM/WB | (pipeline registers) | The flip-flops between two stages, for example between EX and MEM. |
| RV-RT | RISC-V Real-Time | The name of our core. |
| RV32IMAC | RISC-V 32-bit, with I, M, A, C extensions | I = base integer instructions, M = multiply/divide, A = atomic instructions, C = compressed 16-bit instructions. |
| Zfinx | Floating point in integer registers | Float instructions that use the normal x registers, with no separate float register file. |
| Zicsr, Zifencei | (RISC-V extensions) | CSR instructions, and the FENCE.I instruction. |
| CSR | Control and Status Register | Special registers such as `mtval`, `mcause`, `pmpcfg`. |
| M / U mode | Machine mode / User mode | The two privilege levels our core supports. M is the most trusted. |
| DTCM | Data Tightly Coupled Memory | 64 KB of private data memory, wired directly to the LSU, always answers in 1 cycle. |
| ITCM | Instruction Tightly Coupled Memory | 128 KB of private instruction memory, used by IF. |
| TCM | Tightly Coupled Memory | Memory wired directly to the core (not on the shared bus), with a fixed 1-cycle access time. |
| DMA | Direct Memory Access | A block that copies data between memory and peripherals without the core. It is a second master on the bus. |
| RTOS | Real-Time Operating System | Here: FreeRTOS. |
| CAN | Controller Area Network | The standard car network bus. |
| ASIL | Automotive Safety Integrity Level | The safety level from the ISO 26262 standard, from A (lowest) to D (highest). |
| WCET | Worst-Case Execution Time | The longest time a piece of code can take. Real-time software needs it to be known. |
| SRAM | Static Random Access Memory | Here: the 256 KB shared on-chip memory on the bus. |
| ECC | Error Correcting Code | Extra bits stored with each word so memory errors can be found and fixed. |
| SECDED | Single Error Correct, Double Error Detect | The ECC we use: fixes any 1 wrong bit, detects (but cannot fix) 2 wrong bits. |
| 39/32 | (ECC size) | 32 data bits + 7 check bits = 39 bits stored per word. |
| RMW | Read-Modify-Write | Read a word, change part of it, write the whole word back. |
| SB, SH, SW | Store Byte, Store Half-word, Store Word | Store 8, 16 or 32 bits. |
| LB, LH, LW, LBU, LHU | Load Byte, Load Half, Load Word, Load Byte Unsigned, Load Half Unsigned | Load 8, 16 or 32 bits. "Unsigned" fills the upper bits with 0 instead of copying the sign bit. |
| AMO | Atomic Memory Operation | One instruction that reads memory, does a math or logic step, and writes back with nothing else in between (for example AMOADD.W). |
| LR / SC | Load-Reserved / Store-Conditional | A pair of atomic instructions: LR reads and "reserves" an address, SC writes only if the reservation is still valid. |
| ALU | Arithmetic Logic Unit | The logic that adds, compares, ANDs, and so on. |
| PMP | Physical Memory Protection | Up to 8 address ranges, each with read/write/execute rights, checked on every access. |
| OBI | Open Bus Interface | A simple request/grant/response protocol from the OpenHW Group, used for our LSU data port. |
| AHB-Lite | Advanced High-performance Bus, Lite version | The Arm on-chip bus (from the AMBA family) that connects the core to SRAM and peripherals. |
| APB | Advanced Peripheral Bus | A slower, simpler Arm bus for peripherals, reached through an AHB to APB bridge. |
| AMBA | Advanced Microcontroller Bus Architecture | Arm's family of on-chip bus standards (AHB, APB, AXI). |
| `HREADY`, `HRESP`, `HMASTLOCK` | (AHB-Lite signals) | `HREADY` = 0 means the slave needs more time. `HRESP` = ERROR means the access failed. `HMASTLOCK` = 1 keeps the bus locked for the next transfer. |
| FSM | Finite State Machine | Logic that moves between a fixed set of states, such as IDLE, REQ, RESP. |
| IRQ | Interrupt Request | A signal that asks the core to stop and run an interrupt handler. |
| MPRV, MPP | Modify PRiVilege, Machine Previous Privilege | Two fields of the `mstatus` CSR. With MPRV = 1, M-mode loads and stores are checked as if made in the mode held in MPP. |
| `HTRANS`, `HSIZE`, `HPROT`, `HBURST` | (AHB-Lite signals) | Transfer type (IDLE / NONSEQ), transfer size, protection info, burst type. |
| SVA | SystemVerilog Assertions | Checks written in the RTL that fail the simulation when a rule is broken. |
| µs | microsecond | One millionth of a second (100 cycles at 100 MHz). |
| `mtval` | Machine Trap Value register | A CSR that holds extra information about a trap, here the address that caused the fault. |
| `mret` | Machine Return | The instruction that returns from a trap handler. |
| v1 | Version 1 | The first RTL release. |
| RTL | Register Transfer Level | The hardware description code (our SystemVerilog). |
| SV | SystemVerilog | The hardware description language we write the RTL in. |
| KB | Kilobyte | 1024 bytes. |

## Scope

**What this document is for:** it describes the MEM stage of the RV-RT core in enough detail to write the
SystemVerilog code directly from it.

**What it covers:**
- everything inside the Load/Store Unit (LSU): checking the address, splitting misaligned accesses, placing store
  data on the right bytes, the bus state machine, lining up load data, passing results on, and reporting errors;
- the PMP (Physical Memory Protection) check and the atomics unit (both in v1);
- what the LSU sees from the blocks right behind its data port: the address demux, the DTCM (Data Tightly Coupled
  Memory) with its ECC (Error Correcting Code) wrapper, and the bridge from OBI (Open Bus Interface) to AHB-Lite.

**What it does not cover:** the forwarding mux inside EX (the EX owner's document), the inside of the CSR (Control and
Status Register) file and the trap controller, the AHB-Lite bus and the blocks on it (SRAM, peripherals), the inside
of the safety island, and the instruction fetch side.

**Conventions used:**
- A signal is active when it is 1, unless its name ends in `_n` (then active when 0).
- There is one clock, `clk` (100 MHz target, 200 MHz stretch goal), and one reset, `rst_n` (active low, synchronous).
- "Cycle" means one clock cycle.
- Everything in this document is in v1 (the first RTL release), unless a line says "after v1".

---

## 1. Overview

### 1.1 What the MEM stage does

> **In one line:** MEM is stage **4 of 5** (IF → ID → EX → **MEM** → WB). It runs every **load**, **store** and
> **atomic** instruction, and passes every other instruction straight through.

#### Input

One instruction per cycle from the **EX/MEM pipeline register**. For memory instructions, EX has already calculated
the **address** (`alu_result`).

#### What MEM does, by instruction type

| Instruction type | What MEM does | Output |
|---|---|---|
| **Load** (LB, LH, LW, LBU, LHU) | 1. Checks the address (region rules + PMP). <br>2. Sends **1 request**, or **2** if the access crosses a word. <br>3. Aligns the returned data and extends it to 32 bits (sign or zero). | Loaded value → **rd** |
| **Store** (SB, SH, SW) | 1. Checks the address. <br>2. Moves the data to the right byte lanes. <br>3. Sends **1 or 2** write requests. | Nothing to rd |
| **Atomic** (LR.W, SC.W, AMO*.W) | 1. **Reads** the word. <br>2. Calculates the new value in its own small **ALU** (Arithmetic Logic Unit). <br>3. **Writes** it back. <br>The bus stays **locked** between the read and the write. | Old value → **rd** |
| **Anything else** (ADD, shifts, JAL, CSR read, …) | **Nothing.** Passes the EX result on. | `alu_result` → **MEM/WB** register, **and** → **EX** (forwarding) in the same cycle |
| **Any instruction with a fault** | Sends **no request** if the fault is known before the access. Reports **one** exception. | Cause number + faulting address (`mtval`) |

#### Two halves: request in MEM, response in WB

The data memories are **synchronous**: address on one clock edge, data after the **next** edge. So one memory
access always spans **two stages**:

| Half | Works in the cycle of | Contains | Does |
|---|---|---|---|
| **Request side** | **MEM** | Misalign & Split, PMP, Store Aligner, Request FSM | Checks the address, sends the request |
| **Response side** | **WB** | Response tracker, **Load Aligner**, error check | Receives the data or error, gives the final value to WB |

#### Stalls

| Signal | Raised when | Effect |
|---|---|---|
| `lsu_req_stall` | MEM's request is **not accepted yet** (split, DTCM read-modify-write, busy bus) | Holds **IF, ID, EX, MEM**. A bubble goes to WB. |
| `lsu_resp_stall` | WB is **still waiting** for the answer (slow bus) | Holds **all** stages. |

#### ⚠️ Important notes

> - **Load data bypasses the MEM/WB register.** It arrives in the WB cycle and goes straight to the WB write mux and
>   the EX forwarding mux. (The block diagram still shows the old path; see open item 3.)
> - **A load result can never be forwarded from MEM.** The instruction right after a load that uses its result
>   waits **1 cycle** (load-use stall, done in ID).
> - **A flushed instruction never sends a request.** MEM checks for a flush *before* raising `data_req`.
> - **A sent request is never taken back.** The OBI rules require the request to stay until it is accepted
>   (section 5.1 explains how this stays safe).
> - **Same structure as CV32E40P and Ibex:** request in one stage, response in the next.

### 1.2 Block diagram

![MEM stage microarchitecture](img/mem_stage_uarch.png)

Source file: [`img/mem_stage_uarch.drawio`](img/mem_stage_uarch.drawio). Dashed boxes (PMP Check, Atomics Unit) were drawn as "planned"; they are now **in v1**, so the drawing needs updating (open item 3).

### 1.3 The parts inside the LSU

| # | Part | What it does | In v1? |
|---|---|---|---|
| 1 | Misalign Detect & Split | Looks at the lowest 2 address bits and the access size. If the access crosses a 4-byte word boundary, it turns it into 2 word accesses. A misaligned access that stays inside one word (for example LH at offset 1) needs only 1 access. A misaligned atomic is not split; it causes a trap. | Yes |
| 2 | PMP Check | Checks the address (both addresses if split) against the 8 PMP regions in the same cycle. If not allowed, no request is sent and an access fault is raised. | Yes |
| 3 | Store Aligner | Moves the store data onto the correct byte positions of the 32-bit bus and sets the 4 byte-enable bits (`be[3:0]`, one per byte). For a split store it gives the right data for each of the 2 accesses. | Yes |
| 4 | Request / Response FSM | The state machine that talks to memory: send the request, wait until memory accepts it (`data_gnt`), wait for the answer (`data_rvalid`). It also runs the 2-access split and the 2-step atomic sequence, and waits while the DTCM does its read-modify-write for SB/SH. It drives the stall signals. | Yes |
| 5 | Atomics Unit | Small ALU for AMO (Atomic Memory Operation) instructions, plus a reservation register for LR/SC (Load-Reserved / Store-Conditional). Locks the bus during the operation. | Yes |
| 6 | Load Aligner | Works in the WB cycle. Holds the first half of a split load until the second half arrives, picks out the byte, half-word or word, and fills the upper bits with the sign bit or with 0. | Yes |
| 7 | Result Bypass & Forward | Passes the EX result to MEM/WB and sends it back to EX for forwarding (`fwd_rd`, `fwd_data`, `fwd_valid`). | Yes |
| 8 | Exception & mtval | If more than one problem happens at once, picks the most important one, outputs its cause number, and puts the faulting address in `mtval` (Machine Trap Value register). | Yes |

### 1.4 The blocks behind the data port (outside the LSU)

| Block | What it does | In v1? |
|---|---|---|
| Address Demux | Looks at each request address and sends it either to the DTCM or to the AHB-Lite bridge. | Yes |
| DTCM 64 KB + SECDED wrapper | Private data memory, always answers in 1 cycle. Each 32-bit word is stored with 7 extra check bits (SECDED: Single Error Correct, Double Error Detect). 1 wrong bit: fixed and reported. 2 wrong bits: the access returns an error. Both kinds are also reported to the safety island. | Yes |
| OBI to AHB-Lite Bridge | Translates our simple OBI requests into AHB-Lite bus transfers to reach the SRAM and peripherals. If the slave is slow (`HREADY` = 0) the LSU waits. If the slave answers with an error (`HRESP` = ERROR), or does not answer within 16 cycles, the bridge returns an error. | Yes |

### 1.5 How many cycles each access takes

| Access | Cycles spent in MEM (no bus waiting) | Why |
|---|---|---|
| Instruction that is not a load or store | 1 | passes straight through |
| Aligned load or store to the DTCM | 1 | DTCM answers in 1 cycle |
| Misaligned load or store that stays inside one word (LH/SH at offset 1) | 1 (SH to DTCM: 2) | one access with the right byte enables |
| Misaligned load that crosses a word boundary | 2 | split into 2 accesses |
| Misaligned store that crosses a word boundary | 2 (DTCM: 4) | split into 2 partial-word writes; in the DTCM each one is a read-modify-write |
| SB or SH (store byte / half-word) to the DTCM | 2 | the ECC covers the whole word, so the DTCM wrapper reads the word, changes it and writes it back |
| Atomic operation (AMO) | 2 | read, then calculate and write |
| Any access that goes over AHB-Lite | the above, plus bus wait cycles | the LSU waits while `HREADY` = 0; the worst-case wait for each slave will be listed so real-time software can calculate its WCET (Worst-Case Execution Time); errors out after 16 cycles |

### 1.6 What is in v1

**Everything in this document is in v1 (the first RTL release):**
- all RV32I loads and stores (LB, LH, LW, LBU, LHU, SB, SH, SW);
- hardware split of misaligned accesses;
- the DTCM with its SECDED wrapper, and the OBI to AHB-Lite bridge;
- the **PMP check** (8 regions);
- the **atomic instructions**: LR.W, SC.W and all 9 AMO*.W instructions from the A extension;
- all exceptions in section 7 (misaligned atomic, access fault on a region rule, PMP fail, bus error, bus timeout,
  2-bit memory error).

Only the items marked "after v1" in section 10 are left for later.

---

## 2. Design decisions and why we made them

This section lists the 5 big choices for the MEM stage. For each one: what we chose, what else we looked at, why we
chose it, and what it costs us. Later sections only describe *how* the chosen option works.

### 2.0 Summary

| # | Topic | Choice | Cost | In v1? |
|---|---|---|---|---|
| 1 | Misaligned loads and stores | Hardware splits them into 2 aligned accesses | +1 cycle, a merge buffer, a bit more control logic | Yes |
| 2 | Memory error protection | SECDED (Single Error Correct, Double Error Detect) ECC, 39 bits per 32-bit word, on DTCM and ITCM | 7 extra bits per word (+22 % memory bits); SB/SH take +1 cycle | Yes |
| 3 | Atomic instructions | Small AMO ALU inside the LSU, one reservation register, bus lock | A few hundred gates; AMO takes 2 cycles | Yes |
| 4 | Access checking and bus errors | PMP checked in MEM before the request; bus errors and timeouts become access faults | PMP adds logic to the MEM critical path | Yes |
| 5 | How the LSU talks to memory | One simple OBI port, then an address demux, a private DTCM, and an OBI to AHB-Lite bridge | One extra block (the bridge) | Yes |

### 2.1 Decision 1: misaligned accesses are split in hardware

**The problem.** An access is *misaligned* when it does not start on a multiple of its size, for example a 4-byte
load (LW) from address `0x1002`. That load needs bytes `0x1002` to `0x1005`, which sit in two different 32-bit memory
words. The RISC-V standard lets a core either handle this in hardware or raise a "misaligned" trap.

**Options we looked at.**

| Option | How it works | Good | Bad |
|---|---|---|---|
| A. Trap | The LSU raises exception cause 4 (load) or 6 (store). A software handler does the access byte by byte. | Simplest hardware. | The handler takes tens to hundreds of cycles, and how long depends on the software. Bad for real-time timing. |
| **B. Hardware split (chosen)** | The LSU does 2 aligned accesses, one per word, and joins the results. | Fixed, short extra time (+1 cycle). Software never sees it. | Needs a merge buffer and an extra FSM step. |

**Why we chose B.**
- **Predictable timing.** Our core is for real-time automotive control. With B a misaligned access always costs
  exactly 1 more cycle, so the WCET (Worst-Case Execution Time) is easy to calculate. With A it depends on the trap
  handler.
- **Real code does this.** Packed data structures, for example message buffers for CAN (Controller Area Network)
  frames, often have misaligned fields. Compilers also produce misaligned accesses when code uses `packed` structs.
- **The cost is small.** One 16-bit buffer for the first half of the load and one more FSM step.

**Rules that come with it.**
- Only accesses that **cross a 4-byte word boundary** are split. A misaligned access that stays inside one word
  (LH or SH at offset 1) is a single access with byte enables `0110`.
- Before the *first* of the 2 accesses goes out, both addresses are checked (region rules and PMP). If
  either one would fail, neither is sent. So a store is never left **half written** because of a rule the hardware
  could check in advance. (A bus error or memory error on the second part cannot be known in advance; that case is
  covered in section 8.)
- A misaligned access to the **peripheral** address range is not split. It causes an access fault, because reading
  or writing a peripheral register twice can have side effects. The RISC-V standard allows this.
- **Misaligned atomic instructions are not split.** They raise a trap (cause 4 for LR, cause 6 for SC/AMO), because
  an atomic operation has to touch a single word in one go. The RISC-V standard allows this.

### 2.2 Decision 2: SECDED ECC on the tightly coupled memories

**The problem.** Our chip is meant to work in the engine bay (up to 125 °C) and to support safety functions up to
ASIL D (Automotive Safety Integrity Level D, the highest level in the ISO 26262 safety standard). Radiation and heat
can flip a bit in memory (a "soft error"). The hardware has to at least *notice* this, and should fix it when it can.

**Options we looked at.**

| Option | Extra bits per 32-bit word | Finds | Fixes |
|---|---|---|---|
| A. Nothing | 0 | nothing | nothing |
| B. Parity (1 bit per byte) | 4 | any 1 wrong bit per byte | nothing |
| **C. SECDED, 39/32 (chosen)** | 7 | any 1 or 2 wrong bits | any 1 wrong bit |
| D. SECDED per byte | 4 × 5 = 20 | 1 or 2 per byte | 1 per byte |

**Why we chose C.**
- **It fixes the common case.** Almost all soft errors flip a single bit. SECDED corrects it on the fly, so the
  program keeps running, and we still report the event to the safety island.
- **It catches the rare bad case.** Two wrong bits cannot be fixed, but they are detected. The access becomes an
  access fault, and the safety island gets an alarm.
- **It is the industry standard.** Most safety microcontrollers use SECDED on their memories. A tested open-source
  encoder/decoder already exists (OpenTitan `prim_secded_39_32`), so we do not have to design the code ourselves.
- **Option D is too expensive:** 20 extra bits per word instead of 7, almost 3 times as much.

**What it costs.**
- 7 extra bits for every 32 bits stored (about 22 % more memory bits).
- **SB and SH take 2 cycles instead of 1.** The 7 check bits are calculated over the *whole* 32-bit word. Writing
  only 1 or 2 bytes would leave the check bits wrong. So for a byte or half-word store, the DTCM wrapper must read
  the word, put the new bytes in, recalculate the check bits, and write the whole word back. This is a
  read-modify-write (RMW). SW (store word) still takes 1 cycle.

**Where it lives.** The ECC logic sits inside the DTCM wrapper, behind the data port. The LSU only sees normal 32-bit
data and an error signal. This keeps the LSU simple and lets the same wrapper be reused for the ITCM. The LSU FSM
sees the RMW only as the DTCM holding `data_gnt` low for 1 cycle, and simply waits in its request state (section
5). So nothing in the LSU changes when ECC is turned on or off.

### 2.3 Decision 3: atomic instructions handled inside the LSU

**The problem.** The A extension adds atomic instructions. They are needed so that an interrupt handler, the DMA
(Direct Memory Access) engine or the RTOS (Real-Time Operating System, here FreeRTOS) can share data with the main
program without corrupting it. There are two kinds:
- **AMO** (Atomic Memory Operation), for example `AMOADD.W`: read a word, add a value, write it back, with nothing
  else allowed to touch the word in between.
- **LR / SC** (Load-Reserved / Store-Conditional): LR reads a word and "reserves" its address. SC writes only if the
  reservation is still valid, and returns 0 for success or 1 for failure.

**What we chose.**
- **AMO:** a small AMO ALU inside the LSU. The AMO takes 2 cycles: read, then calculate and write. During this time
  the bus is locked (`lock`, which becomes `HMASTLOCK` on AHB-Lite) so no other bus master, such as the DMA, can get
  in between.
- **LR / SC:** one reservation register holding {valid bit, address}. It is cleared by SC (whether it succeeds or
  not), by any trap or interrupt, and by `mret` (Machine Return).
- **Where atomics are allowed:** DTCM and SRAM only. An atomic to a peripheral address causes an access fault,
  because peripherals have side effects and do not support locking.
- **The `aq` / `rl` bits** (acquire / release ordering hints) are accepted but do nothing. Our core is single-issue,
  in-order and has only one core, so every memory access already happens in program order.

**Why this way.**
- **Using the LSU's own ALU** keeps the bus simple. The other option is to send the operation to the memory and let
  the memory do the math ("far atomics"). That needs an ALU in every memory that should support atomics.
- **One reservation register** is enough because we have one core. The RISC-V standard allows a simple
  reservation like this.
- **Clearing the reservation on every trap and interrupt** is the simplest rule that is always correct. An
  interrupt handler might write to the same address, so after any interrupt the SC must fail and the software tries
  again.

**In v1.** The atomics are part of the first RTL release (decided 2026-12-18). They need the AMO_WR FSM state, the
bus lock (`data_lock` → `HMASTLOCK`) and the A-extension compliance tests.

### 2.4 Decision 4: access checking (PMP) and bus error handling

**The problem.** User-mode (U mode) software must not be able to read or write memory it is not allowed to touch.
And when the bus or a peripheral fails, the core must not hang forever.

**What we chose.**

| Item | Choice |
|---|---|
| PMP (Physical Memory Protection), in v1 | 8 regions. Checked **inside MEM, in the same cycle, before the request** is sent. For a split access, both addresses are checked. If the check fails, nothing is sent to memory and the instruction gets a load access fault (cause 5) or store access fault (cause 7). If this makes MEM too slow to meet the clock target, the fallback is to do the check at the end of EX. |
| Slave is slow (`HREADY` = 0) | The LSU just waits (stalls). |
| Slave answers with an error (`HRESP` = ERROR) | Becomes a load or store access fault (cause 5 / 7). |
| Slave never answers | The bridge stops waiting after **16 cycles** and returns an error, which becomes an access fault. |
| Real-time timing | The worst-case number of wait states for each slave will be written down, so real-time software can calculate its WCET. |

**Why.**
- **Checking before the request** means a forbidden access never reaches memory or a peripheral. This matters for
  security (ISO/SAE 21434, the automotive cybersecurity standard): a forbidden read should not even touch the
  peripheral, because reading some peripheral registers changes their state.
- **Checking in MEM, not in EX,** keeps EX short (EX already has the adder that computes the address). The fallback
  is written down in case timing fails.
- **A timeout** is needed for safety. Without it, a broken peripheral could freeze the core forever, and a
  frozen core cannot even report the fault.

### 2.5 Decision 5: the LSU has one simple OBI port, with a demux and a bridge behind it

**The problem.** The LSU has to reach two very different kinds of memory:
- the **DTCM**, private to the core, which always answers in exactly 1 cycle, and
- everything on the **AHB-Lite bus** (SRAM, peripherals), which may take many cycles and is shared with other bus
  masters such as the DMA.

How should the LSU's own port look?

**Options we looked at.**

| Option | How it works |
|---|---|
| A1. The LSU speaks AHB-Lite, DTCM on the bus | The LSU has one AHB-Lite master port. The DTCM is just another slave on the shared AHB-Lite bus. |
| A2. The LSU speaks two protocols | The LSU has a private DTCM port *and* its own AHB-Lite master port, and picks one inside the LSU. |
| **B. One OBI port + demux + bridge (chosen)** | The LSU has one simple OBI (Open Bus Interface) port: request, grant, response. Behind it, an address demux sends each request either to the private DTCM or to a small bridge that converts OBI into AHB-Lite. |

**Why not A1?** Because the DTCM would lose its **fixed timing**. On a shared bus, a DTCM access can be delayed
whenever the DMA or another master is using the bus. The whole reason for a *tightly coupled* memory is that it
always answers in 1 cycle, so real-time code that lives in the DTCM has a known WCET. A1 throws that away. AHB-Lite
also uses a 2-phase (address, then data) pipeline, which adds complexity even for the simple 1-cycle case.

**Why not A2?** Because the LSU would have to implement **two different protocols** and choose between them. That
means two sets of handshake logic, two kinds of error handling and two kinds of wait-state handling inside the LSU.
That is more logic in the LSU, more states in its FSM, and roughly double the cases to verify.

**Why B?**
- **The DTCM stays private and deterministic.** It is never on the shared bus, so it always answers in 1 cycle.
- **The LSU only knows one protocol.** OBI is a simple request/grant/response handshake. The LSU FSM does not care
  whether the answer comes from the DTCM after 1 cycle or from the bus after 10 cycles. It just waits for `rvalid`.
- **Protocol details stay in one place.** All the AHB-Lite rules (address and data phases, `HREADY`, `HRESP`,
  `HMASTLOCK`, the 16-cycle timeout) live in the bridge, which can be tested on its own.
- **It is proven.** OpenHW Group cores (CV32E40P, CV32E40S) and lowRISC Ibex use the same idea: a simple
  request/grant/response data port, with the bus protocol handled outside the core.
- **ECC fits naturally.** The SECDED logic sits in the DTCM wrapper behind the port, so the LSU does not need to know
  about it.
- **Easy to extend.** A new memory region (for example a cache or another TCM) only needs a new branch on the demux.

**What it costs.** One extra block (the bridge) and one extra conversion step on bus accesses. The bridge is small,
and the 1-cycle DTCM path does not go through it.

---

## 3. Interfaces

This section lists every signal that enters or leaves the LSU. Direction is seen from the LSU: **in** = into the LSU,
**out** = out of the LSU. Suggested SystemVerilog module name: `rvrt_lsu`. Suggested port names add `_i` / `_o`
to the names below (for example `data_req_o`).

### 3.1 Parameters

| Parameter | Default | Meaning |
|---|---|---|
| `DTCM_BASE` | TBD (memory map is open, see section 10) | Start address of the DTCM. |
| `DTCM_SIZE` | 64 KB | Size of the DTCM. |
| `SRAM_BASE`, `SRAM_SIZE` | TBD, 256 KB | Shared SRAM on the AHB-Lite bus. |
| `PERIPH_BASE`, `PERIPH_SIZE` | TBD | Peripheral address range. No splits and no atomics are allowed here. |
| `PMP_EN` | 1 | 1 = PMP check is built in (0 only for quick debug builds). |
| `PMP_REGIONS` | 8 | Number of PMP regions. |
| `ATOMIC_EN` | 1 | 1 = atomics unit is built in. If set to 0 for a debug build, ID must treat atomic instructions as illegal. |

### 3.2 Clock and reset

| Signal | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Core clock. Everything in the LSU changes on the rising edge. |
| `rst_n` | in | 1 | Reset, active low, synchronous. After reset: FSM in IDLE, nothing pending, reservation cleared. |

### 3.3 From the EX/MEM pipeline register

All of these come from flip-flops, so they are stable for the whole cycle.

| Signal | Dir | Width | Description |
|---|---|---|---|
| `ex_mem_valid` | in | 1 | 1 = there is a real instruction in MEM this cycle (0 = bubble). |
| `ex_mem_pc` | in | 32 | Address of the instruction (passed on, used for traps). |
| `ex_mem_alu_result` | in | 32 | For loads, stores and atomics: the memory address (rs1 + offset). For other instructions: the result to write back. |
| `ex_mem_store_data` | in | 32 | rs2 value (already forwarded in EX). Store data, or the operand of an AMO / SC. |
| `ex_mem_mem_read` | in | 1 | 1 = instruction reads memory (loads, LR, AMO). |
| `ex_mem_mem_write` | in | 1 | 1 = instruction writes memory (stores, SC, AMO). |
| `ex_mem_mem_size` | in | 2 | 00 = byte, 01 = half-word, 10 = word, 11 = not used. |
| `ex_mem_mem_unsigned` | in | 1 | 1 = LBU / LHU (fill with 0), 0 = fill with the sign bit. |
| `ex_mem_atomic` | in | 1 | 1 = an A-extension instruction. |
| `ex_mem_amo_op` | in | 5 | The funct5 field of the A instruction: 00010 LR, 00011 SC, 00001 SWAP, 00000 ADD, 00100 XOR, 01100 AND, 01000 OR, 10000 MIN, 10100 MAX, 11000 MINU, 11100 MAXU. |
| `ex_mem_rd_addr` | in | 5 | Destination register. |
| `ex_mem_reg_write` | in | 1 | 1 = the instruction writes rd (already 0 when rd = x0). |
| `ex_mem_wb_sel` | in | 2 | Which value WB writes to rd. Proposed: 00 = `alu_result`, 01 = LSU data, 10/11 = left for the WB owner. To be agreed with WB. |
| `ex_mem_exc_valid` | in | 1 | 1 = an earlier stage already found an exception for this instruction (for example illegal instruction). The LSU then sends **no** request. |
| `ex_mem_exc_cause` | in | 5 | Cause number of that earlier exception. |
| `ex_mem_exc_tval` | in | 32 | `mtval` value of that earlier exception. |

The last 3 signals are an assumption: they depend on the pipeline register agreement (section 10).

### 3.4 To the MEM/WB pipeline register

These are combinational outputs of the MEM stage. The MEM/WB register stores them at the end of the cycle when the
instruction moves on.

| Signal | Dir | Width | Description |
|---|---|---|---|
| `mem_valid` | out | 1 | 1 = a real instruction moves into WB this cycle. 0 while the LSU is still busy with the request side (a bubble goes to WB). |
| `mem_pc` | out | 32 | Passed on from `ex_mem_pc`. |
| `mem_rd_addr` | out | 5 | Passed on. |
| `mem_reg_write` | out | 1 | Passed on. |
| `mem_wb_sel` | out | 2 | Passed on. Forced to 00 (ALU) for an SC that fails without a memory access (result is in `mem_alu_result`). |
| `mem_alu_result` | out | 32 | Passed on from `ex_mem_alu_result`. For a failed SC: the value 1. |
| `mem_lsu_op` | out | 1 | 1 = this instruction has a memory response coming in the WB cycle. WB must wait for `lsu_wb_rvalid`. |
| `mem_exc_valid` | out | 1 | 1 = this instruction has an exception found up to and including MEM. |
| `mem_exc_cause` | out | 5 | Cause number (see section 7). |
| `mem_exc_tval` | out | 32 | Value for `mtval` (see section 7). |

### 3.5 To the WB stage (response side, combinational in the WB cycle)

The load data does **not** go through the MEM/WB register. It comes from memory during the WB cycle, goes through the
Load Aligner, and goes straight to the WB write mux and to the EX forwarding mux.

| Signal | Dir | Width | Description |
|---|---|---|---|
| `lsu_wb_rvalid` | out | 1 | 1 = the last response of the instruction in WB arrived this cycle (for a split access: the second one). |
| `lsu_wb_rdata` | out | 32 | Final 32-bit value for rd: the aligned and extended load data, the old memory value for an AMO, or 0 for a successful SC. Valid when `lsu_wb_rvalid` = 1. |
| `lsu_wb_err` | out | 1 | 1 = the memory answered with an error (bus error, timeout, 2-bit ECC error). Valid when `lsu_wb_rvalid` = 1. |
| `lsu_wb_err_cause` | out | 5 | 5 (load access fault) or 7 (store/AMO access fault). |
| `lsu_wb_err_tval` | out | 32 | Address of the part that failed. |

### 3.6 Forwarding to EX

| Signal | Dir | Width | Description |
|---|---|---|---|
| `fwd_mem_valid` | out | 1 | 1 = `fwd_mem_data` can be used by EX. Equals `ex_mem_valid & ex_mem_reg_write & !ex_mem_mem_read & !ex_mem_atomic`. Loads, LR, SC and AMO are excluded because their value only exists in WB (ID's load-use stall, rule H2 in DOC-11-ID, covers them). |
| `fwd_mem_rd` | out | 5 | Destination register of the instruction in MEM. |
| `fwd_mem_data` | out | 32 | `ex_mem_alu_result`. |

The forward from WB to EX is driven by the WB stage. For loads it must use `lsu_wb_rdata` (not the MEM/WB register).

### 3.7 Pipeline controller

| Signal | Dir | Width | Description |
|---|---|---|---|
| `lsu_req_stall` | out | 1 | 1 = the instruction in MEM must stay in MEM next cycle (its last request was not granted yet). The controller holds IF, ID, EX and MEM and sends a bubble into WB. |
| `lsu_resp_stall` | out | 1 | 1 = the instruction in WB is waiting for its response (`mem_lsu_op` = 1 and no `data_rvalid` this cycle). The controller holds **all** stages. |
| `lsu_busy` | out | 1 | 1 = the LSU is in the middle of a sequence (split, AMO) or a response is pending. The controller must not take an interrupt while this is 1 (see 8.6). |
| `flush_mem` | in | 1 | 1 = kill the instruction in MEM this cycle (an older instruction in WB is trapping, or an interrupt is being taken). The LSU must not raise `data_req` for it. |
| `trap_taken` | in | 1 | 1 = the core takes a trap or interrupt this cycle. Clears the LR/SC reservation. |
| `mret_done` | in | 1 | 1 = an `mret` (Machine Return) completes this cycle. Clears the reservation. |

### 3.8 From the CSR file (for PMP)

| Signal | Dir | Width | Description |
|---|---|---|---|
| `pmpcfg` | in | 2 × 32 | `pmpcfg0`, `pmpcfg1`: 8 bits per region (R, W, X, A[1:0] mode, L lock). |
| `pmpaddr` | in | 8 × 32 | `pmpaddr0` to `pmpaddr7`: region addresses (bits [33:2] of the address). |
| `priv_mode` | in | 2 | Current privilege mode: 11 = M, 00 = U. |
| `mstatus_mprv` | in | 1 | MPRV (Modify PRiVilege) bit. When 1 in M mode, loads and stores are checked as if in the mode in `mstatus_mpp`. |
| `mstatus_mpp` | in | 2 | MPP (Machine Previous Privilege) field. |

### 3.9 OBI data port (to the address demux)

The port follows OBI (Open Bus Interface) version 1 rules: a request is made with `data_req`; it is accepted in the
cycle where `data_req` and `data_gnt` are both 1; the answer comes later with `data_rvalid`. The LSU has at most
**one** request waiting for its answer at any time.

| Signal | Dir | Width | Description |
|---|---|---|---|
| `data_req` | out | 1 | 1 = the LSU makes a request. Once 1, it stays 1 and all request signals stay unchanged until `data_gnt` = 1. |
| `data_gnt` | in | 1 | 1 = the request is accepted this cycle. The DTCM normally keeps it at 1; it drops it for 1 cycle during an ECC read-modify-write. |
| `data_addr` | out | 32 | **Word address**: `{addr[31:2], 2'b00}`. Which bytes are used is given by `data_be`. |
| `data_we` | out | 1 | 1 = write, 0 = read. |
| `data_be` | out | 4 | Byte enables, one bit per byte lane. Always a run of neighbouring 1s, never 0000. |
| `data_wdata` | out | 32 | Write data, already moved to the right byte lanes. |
| `data_lock` | out | 1 | 1 = keep the bus locked for this request and the next one (AMO read then write). Becomes `HMASTLOCK` on AHB-Lite. |
| `data_rvalid` | in | 1 | 1 = the answer to the accepted request is here. Comes at least 1 cycle after the grant. |
| `data_rdata` | in | 32 | Read data (valid with `data_rvalid` on a read). |
| `data_err` | in | 1 | 1 = the access failed (valid with `data_rvalid`). |

There is no `rready`: the LSU always accepts the answer.

### 3.10 Behind the port: DTCM wrapper and AHB-Lite bridge (for reference)

These are not LSU ports but the LSU depends on their behaviour.

| Block | Signal | Dir (from block) | Width | Description |
|---|---|---|---|---|
| DTCM wrapper | `ecc_err_corr` | out | 1 | 1-cycle pulse: a 1-bit error was found and corrected. Goes to the safety island. |
| DTCM wrapper | `ecc_err_uncorr` | out | 1 | 1-cycle pulse: a 2-bit error was found. Goes to the safety island. The same access also returns `data_err` = 1. |
| DTCM wrapper | `ecc_err_addr` | out | 32 | Address of the word with the error (for the safety island's log). |
| Bridge | `HADDR` | out | 32 | Byte address. Low 2 bits made from `data_be`. |
| Bridge | `HTRANS` | out | 2 | 10 = NONSEQ for a transfer, 00 = IDLE otherwise. No bursts. |
| Bridge | `HWRITE` | out | 1 | Copy of `data_we`. |
| Bridge | `HSIZE` | out | 3 | 000 byte, 001 half, 010 word, made from `data_be` (section 4.3). |
| Bridge | `HBURST` | out | 3 | Always 000 (SINGLE). |
| Bridge | `HPROT` | out | 4 | Bit 0 = 1 (data access), bit 1 = 1 when the access is made in M mode. Bits 2, 3 = 0. |
| Bridge | `HMASTLOCK` | out | 1 | From `data_lock`. |
| Bridge | `HWDATA` | out | 32 | Copy of `data_wdata`, one cycle later (AHB data phase). |
| Bridge | `HRDATA` | in | 32 | Read data. |
| Bridge | `HREADY` | in | 1 | 0 = slave needs more time. |
| Bridge | `HRESP` | in | 1 | 1 = ERROR. |

---

## 4. What each part does (function table)

### 4.1 Overview table

"Cycle" says when the part does its work: **MEM** = while the instruction is in MEM, **WB** = in the WB cycle.

| Part | Inputs from | What it does | Cycle | Outputs to |
|---|---|---|---|---|
| Misalign Detect & Split | EX/MEM (`alu_result`, `mem_size`, `atomic`) | Finds the byte offset, decides 1 or 2 accesses, makes both word addresses and both byte-enable masks, raises "misaligned atomic". Decides the region of each part. | MEM | PMP Check, FSM, Exception |
| PMP Check | Split (both word addresses), CSR file | Checks each part against the 8 regions with the current privilege. | MEM | FSM (allowed / not), Exception |
| Store Aligner | EX/MEM (`store_data`, `mem_size`), Split (offset) | Rotates the store data left by `8 × offset` bits. The same rotated word is used for both parts of a split. | MEM | OBI `data_wdata` |
| Request FSM | everything above, `flush_mem`, OBI `data_gnt`, response side | Decides when to raise `data_req`, which part is sent, holds the request until granted, raises `lsu_req_stall`. | MEM | OBI port, controller |
| Atomics Unit | `data_rdata`, `store_data`, `amo_op`, reservation | Calculates the new value for AMO; keeps the LR/SC reservation; decides SC success. | MEM (2nd cycle) | OBI `data_wdata`, `data_lock` |
| Response tracker | OBI `data_rvalid`, `data_rdata`, `data_err` | Remembers what the pending request was (which part, offset, size, sign, address). Stores the first part of a split. | MEM and WB | Load Aligner, Exception |
| Load Aligner | Response tracker, `data_rdata` | Merges the 2 parts, rotates right by `8 × offset`, keeps byte / half / word, extends with sign or 0. | WB | `lsu_wb_rdata` |
| Result Bypass & Forward | EX/MEM | Passes the ALU result and control bits on; drives the forward signals. | MEM | MEM/WB, EX |
| Exception & mtval | Split, PMP, region check, response tracker, EX/MEM `exc_*` | Picks the highest-priority exception and its `mtval`. | MEM and WB | MEM/WB, WB |

### 4.2 Misalign Detect & Split (exact rules)

```
offset  = alu_result[1:0]
nbytes  = (mem_size == 2'b00) ? 1 : (mem_size == 2'b01) ? 2 : 4
crosses = (offset + nbytes) > 4                       // needs 2 accesses

be_full = (mem_size == 2'b00) ? 4'b0001 : (mem_size == 2'b01) ? 4'b0011 : 4'b1111
be_wide = {4'b0000, be_full} << offset                // 8 bits: low 4 = part 1, high 4 = part 2

part1_addr = {alu_result[31:2], 2'b00}                part1_be = be_wide[3:0]
part2_addr = {alu_result[31:2] + 30'd1, 2'b00}        part2_be = be_wide[7:4]     // only if crosses

misaligned_atomic = atomic && (offset != 2'b00)       // atomics are always word size
```

Every case:

| Access | offset 0 | offset 1 | offset 2 | offset 3 |
|---|---|---|---|---|
| byte | 0001 | 0010 | 0100 | 1000 |
| half | 0011 | 0110 | 1100 | 1000 + 0001 (split) |
| word | 1111 | 1110 + 0001 (split) | 1100 + 0011 (split) | 1000 + 0111 (split) |

Region rules (checked here, before any request):
- Both parts must be in the **same region** (DTCM, SRAM, peripherals or "other"). If not: access fault.
- A split access to the **peripheral** range: access fault (no split on peripherals).
- An atomic to anything except DTCM or SRAM: access fault.

### 4.3 Store Aligner

```
wdata = rotate_left(store_data, 8 * offset)     // byte i of store_data goes to lane (i + offset) mod 4
```

Example: `SW` of `0xDDCCBBAA` at offset 2 gives `wdata = 0xBBAADDCC`. Part 1 (`be = 1100`) writes lanes 2-3 =
`AA`, `BB`. Part 2 (`be = 0011`) writes lanes 0-1 = `CC`, `DD`. One rotator serves both parts.

How the bridge turns `data_be` into AHB-Lite `HSIZE` and `HADDR[1:0]`:

| `data_be` | Read | Write |
|---|---|---|
| 0001 / 0010 / 0100 / 1000 | byte at lane 0 / 1 / 2 / 3 | same |
| 0011 / 1100 | half at 0 / 2 | same |
| 1111 | word | word |
| 0110, 1110, 0111 (not a legal single AHB transfer) | read the whole word (`HSIZE` = word); the LSU only uses the bytes it needs | 2 AHB transfers (for example 0110 = byte at 1 + byte at 2). Costs extra bus cycles. |

AHB-Lite has no byte strobes, so these 3 patterns need this special handling. They only happen for SRAM, because
misaligned accesses to peripherals fault before reaching the bus.

### 4.4 Load Aligner

```
merged   = (part 2 exists) ? (rdata_part2 & mask(part2_be)) | (merge_buf_q & mask(part1_be))
                           : rdata
shifted  = rotate_right(merged, 8 * offset)
result   = mem_size == byte : {unsigned ? 24'b0 : {24{shifted[7]}},  shifted[7:0]}
           mem_size == half : {unsigned ? 16'b0 : {16{shifted[15]}}, shifted[15:0]}
           mem_size == word : shifted
```

`mask(be)` turns each enable bit into 8 bits (for example `1100` → `0xFFFF0000`).
For AMO the result is the saved old value; for SC it is 0 (success).

### 4.5 Response tracker (the LSU's own small register)

This register belongs to the LSU, not to the MEM/WB pipeline register. It holds what the response side needs:

| Field | Width | Meaning |
|---|---|---|
| `pend_q` | 1 | 1 = a request was granted and its answer has not come yet. |
| `last_q` | 1 | 1 = the pending answer is the last one of the instruction (goes to WB). 0 = first part of a split, or AMO read. |
| `we_q` | 1 | The pending request was a write. |
| `offset_q`, `size_q`, `unsigned_q` | 2, 2, 1 | For the Load Aligner. |
| `be1_q`, `be2_q` | 4, 4 | Byte masks for merging. |
| `addr_q` | 32 | Address of the pending part (for `mtval` if it fails). |
| `is_store_q` | 1 | Picks cause 5 or 7 on an error. |
| `merge_buf_q` | 32 | First part of a split load, or the old value of an AMO. |
| `err1_q` | 1 | First part of a split came back with an error. |

### 4.6 Atomics Unit

| Instruction | Request sequence | rd gets | Notes |
|---|---|---|---|
| LR.W | 1 read | loaded word | On success: reservation = {1, word address}. |
| SC.W | if reservation valid and address matches: 1 write; else no request | 0 = success, 1 = fail | Reservation is cleared in both cases. |
| AMO*.W | read (lock = 1), then write (lock = 1) | old value | New value = `op(old, rs2)` from the AMO ALU. MIN/MAX are signed, MINU/MAXU unsigned. |

Reservation cleared by: any SC, `trap_taken`, `mret_done`, reset.

### 4.7 Exception & mtval

See section 7 for the full list and priority. The block has two outputs: one at the end of MEM (`mem_exc_*`, for
rule violations found before any request) and one in WB (`lsu_wb_err*`, for errors in the answer).

---

## 5. State machines

### 5.1 Request FSM (MEM side)

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> IDLE : no memory op / exception / flush_mem
    IDLE --> IDLE : single access granted
    IDLE --> REQ1 : request raised, data_gnt = 0
    IDLE --> REQ2 : split, part 1 granted
    IDLE --> AMO_WR : AMO read granted
    REQ1 --> REQ1 : data_gnt = 0 (hold request)
    REQ1 --> IDLE : single access granted
    REQ1 --> REQ2 : split, part 1 granted
    REQ1 --> AMO_WR : AMO read granted
    REQ2 --> REQ2 : waiting for part 1 answer, or data_gnt = 0
    REQ2 --> IDLE : part 2 granted
    REQ2 --> IDLE : part 1 answer has an error (part 2 not sent)
    AMO_WR --> AMO_WR : waiting for read answer, or data_gnt = 0
    AMO_WR --> IDLE : write granted
    AMO_WR --> IDLE : read answer has an error (no write)
```

| State | `data_req` | What is sent | `lsu_req_stall` | Leaves when |
|---|---|---|---|---|
| IDLE | 1 if `start` (below) | part 1 (or AMO read) | 1 if `start`, unless it is a single access and granted now. 0 when there is no memory op, or the instruction is flushed or has a rule fault (it goes to WB with its exception). | as in the diagram |
| REQ1 | 1 (must stay 1) | part 1 (or AMO read), unchanged | 1 unless granted now and single | `data_gnt` = 1 |
| REQ2 | 1 once `!pend_q` or part-1 answer arrives now without error | part 2 | 1 unless part 2 granted now | part 2 granted, or part-1 error |
| AMO_WR | 1 once the read answer arrives now without error | write of `op(old, rs2)` | 1 unless granted now | write granted, or read error |

```
start = ex_mem_valid && (mem_read || mem_write) && !ex_mem_exc_valid
        && !rule_fault            // misaligned atomic, region rules, PMP fail, SC without reservation
        && !flush_mem
        && (!pend_q || data_rvalid)              // at most 1 pending answer
        && !(data_rvalid && data_err)            // an older access is failing right now
```

**Why a raised request is never dropped:** the OBI rules say that once `data_req` is 1, it must stay 1 with the same
address and data until `data_gnt`. To make this safe, `start` only becomes 1 when nothing older can still trap:
older memory answers are back (or arriving now without error), and the controller is not flushing MEM. After that
the only thing that could interrupt is an interrupt, and the controller waits for `lsu_busy` = 0 (section 8.6).

### 5.2 Response tracker (WB side)

```mermaid
stateDiagram-v2
    [*] --> NONE
    NONE --> WAIT_FIRST : split part 1 or AMO read granted
    NONE --> WAIT_LAST : single access granted
    WAIT_FIRST --> WAIT_FIRST : no data_rvalid
    WAIT_FIRST --> WAIT_LAST : data_rvalid (save to merge_buf_q) and next part granted
    WAIT_FIRST --> HOLD : data_rvalid (save to merge_buf_q), next part not granted yet
    HOLD --> HOLD : next part not granted yet
    HOLD --> WAIT_LAST : next part granted
    WAIT_FIRST --> NONE : data_rvalid with data_err (report fault)
    WAIT_LAST --> WAIT_LAST : no data_rvalid (lsu_resp_stall = 1)
    WAIT_LAST --> NONE : data_rvalid, nothing new granted
    WAIT_LAST --> WAIT_LAST : data_rvalid and a new single access granted the same cycle
    WAIT_LAST --> WAIT_FIRST : data_rvalid and a new split granted the same cycle
```

`HOLD` means the first answer is saved but the second request has not been granted yet (for example the DTCM is
doing an RMW). In `WAIT_LAST`, a `data_rvalid` makes `lsu_wb_rvalid` = 1 and the Load Aligner output is written by WB in that same
cycle.

---

## 6. Timing diagrams

One column is one clock cycle. Each diagram's source is a WaveDrom file in [`wave/`](wave/); the pictures are made
with `wavedrom-cli -i X.json -s X.svg`. "A" is a word address in the DTCM, "S" one in the SRAM, "P" one in the
peripheral range.

### 6.1 Aligned load from the DTCM

![aligned load](wave/01_load_aligned_dtcm.svg)

Cycle 1: LW is in MEM, sends the request, the DTCM grants it at once. Cycle 2: LW is in WB, the data comes back, the
Load Aligner gives the final value, WB writes x5. No stall. If the next instruction needs x5, ID inserts one bubble
(load-use stall) and the value is forwarded from WB.

### 6.2 Aligned store (SW) to the DTCM

![aligned store](wave/02_store_aligned_dtcm.svg)

Same as the load. The DTCM answers the write with `data_rvalid` in WB, so a write error is reported precisely.

### 6.3 Misaligned load that crosses a word

![split load](wave/03_load_split_dtcm.svg)

Cycle 1: part 1 (bytes 2-3 of word A). `lsu_req_stall` = 1, so the LW stays in MEM. Cycle 2: part 2 (bytes 0-1 of
word A+4) is sent, and part 1's data comes back into `merge_buf_q`. Cycle 3: LW is in WB, part 2's data comes
back and is merged. Cost: +1 cycle.

### 6.4 SB / SH to the DTCM (ECC read-modify-write)

![store byte RMW](wave/04_store_byte_rmw_dtcm.svg)

The DTCM wrapper sees a write with `be` not equal to 1111. Cycle 1: it reads the word and holds `data_gnt` = 0.
Cycle 2: it merges the new byte, calculates the new check bits, writes, and gives `data_gnt` = 1. The LSU just
holds the request (REQ1). Cost: +1 cycle.

### 6.5 AMO

![AMO](wave/05_amo_dtcm.svg)

Cycle 1: read with `data_lock` = 1. Cycle 2: the old value comes back, the AMO ALU adds x7, the write is sent in the
same cycle, still locked. The old value is saved in `merge_buf_q` and goes to rd in WB (cycle 3).

### 6.6 Load over AHB-Lite with wait states

![AHB wait states](wave/06_load_ahb_wait.svg)

Cycle 1: the bridge puts the address on AHB (address phase) and grants. Cycles 2-3: the SRAM holds `HREADY` = 0.
The LW is in WB waiting, so `lsu_resp_stall` = 1 and the whole pipeline is frozen. Cycle 4: `HREADY` = 1, the data
arrives. The bridge counts wait cycles; at 16 it gives up and returns `data_err` = 1.

### 6.7 Bus error on a store

![bus error](wave/07_bus_error.svg)

AHB-Lite signals an error with 2 cycles of `HRESP` = 1 (first with `HREADY` = 0, then with `HREADY` = 1). In cycle 3
the bridge returns `data_rvalid` and `data_err`. The SW is in WB, so WB takes a store access fault (cause 7, `mtval`
= P). In the same cycle the younger LW in MEM does **not** raise `data_req` (`start` is blocked by `data_err` and by
`flush_mem`), so it has no side effect.

---

## 7. Exceptions

### 7.1 What the LSU can report

| Cause | Name | When | `mtval` | Found in |
|---|---|---|---|---|
| 4 | Load address misaligned | LR.W with address not a multiple of 4 | the address | MEM |
| 6 | Store/AMO address misaligned | SC.W or AMO*.W with address not a multiple of 4 | the address | MEM |
| 5 | Load access fault | Load or LR: split crosses regions, split to peripherals, LR to peripherals, PMP fail | address of the part that fails (section 7.3) | MEM |
| 7 | Store/AMO access fault | Store, SC or AMO: same rules as above | address of the part that fails | MEM |
| 5 | Load access fault | Load or LR: bus error, bus timeout, 2-bit ECC error | address of the part that failed | WB |
| 7 | Store/AMO access fault | Store, SC or AMO: bus error, timeout, 2-bit ECC error (also during the DTCM RMW read) | address of the part that failed | WB |
| none | SC fails | Reservation missing or address different | none: rd = 1, no trap | MEM |
| none | 1-bit ECC error | Corrected by the DTCM wrapper | none: reported to the safety island only | (DTCM) |

An AMO that fails on its read is a **store/AMO** fault (cause 7), as the RISC-V standard requires.

### 7.2 Priority (one instruction, highest first)

1. Exception from an earlier stage (`ex_mem_exc_valid`): passed on unchanged, no request.
2. Misaligned atomic (cause 4 / 6).
3. Access fault from a rule check in MEM (cause 5 / 7): region rules, then PMP part 1, then PMP part 2.
4. Access fault from the answer in WB (cause 5 / 7): part 1 first, then part 2.

The RISC-V standard lets misaligned come before or after access faults. We put it first because it needs no
address decoding.

### 7.3 `mtval` for split accesses

The RISC-V privileged standard says that if a split access faults, `mtval` holds the address of the **part** that
caused the fault. So:
- part 1 fails: `mtval` = the original address (`alu_result`);
- part 2 fails: `mtval` = `part2_addr` (start of the next word).

---

## 8. Corner cases

| # | Case | What the hardware does |
|---|---|---|
| 8.1 | A load to x0 | The access still happens (a load from a peripheral can have a side effect). `reg_write` is 0, so nothing is written. |
| 8.2 | Back-to-back loads to the DTCM | Full speed: the second request goes out in the same cycle as the first answer arrives (`!pend_q \|\| data_rvalid`). |
| 8.3 | Load followed by an instruction that uses its result | ID adds 1 bubble (load-use stall, DOC-11-ID rule H2); the value is forwarded from WB using `lsu_wb_rdata`. |
| 8.4 | Store followed by a load to the same address | Correct without extra logic: there is only 1 pending access and they are done in order. |
| 8.5 | Split store: part 2 gets a bus or ECC error | Part 1 is already written. The trap is still precise (taken in WB, `mtval` = part 2 address), but memory is partly updated. The RISC-V standard allows this. Software should not rely on misaligned stores to SRAM being all-or-nothing. |
| 8.6 | Interrupt arrives in the middle of a split or AMO | Not taken until `lsu_busy` = 0. Worst extra delay: 2 accesses × (1 + 16-cycle bus limit), well inside the 1 µs (100 cycles) interrupt target. |
| 8.7 | Trap in WB in the same cycle MEM wants to start a request | `flush_mem` = 1 blocks `start`. No request is sent. |
| 8.8 | Older access returns an error in the same cycle MEM wants to start | `start` is also blocked by `data_rvalid && data_err` directly, so this does not depend on the controller's timing. |
| 8.9 | Split that wraps around address 0xFFFF_FFFC | Part 2 address becomes 0x0000_0000, a different region: access fault before any request. |
| 8.10 | Split that crosses from the end of the DTCM into the next region | Access fault (both parts must be in the same region). |
| 8.11 | Misaligned access inside one word (LH/SH at offset 1) | One access with `be` = 0110. On AHB the bridge reads the whole word (load) or makes 2 byte writes (store). |
| 8.12 | SB/SH to the DTCM where the RMW read finds a 2-bit ECC error | The wrapper does not write. It answers with `data_err` = 1: store access fault. |
| 8.13 | SB/SH to the DTCM where the RMW read finds a 1-bit error | The wrapper corrects the word, merges, and writes back a clean word. This also repairs the memory. |
| 8.14 | 1-bit error on a normal load | Data is corrected for the core; the word in memory stays wrong until it is written again (no automatic scrub in v1, see section 10). |
| 8.15 | Peripheral never answers | The bridge returns `data_err` after 16 wait cycles: access fault. The AHB-Lite transfer itself must also be ended by the bus fabric (section 10). |
| 8.16 | SC without a previous LR, or after an interrupt | Reservation is invalid: no request, rd = 1. |
| 8.17 | LR / SC on a buffer the DMA also writes | Not detected (the reservation only watches the core). Software must not use LR/SC on DMA buffers. |
| 8.18 | Atomic to a peripheral | Access fault (cause 5 for LR, 7 for SC/AMO), no request. |
| 8.19 | A bubble (`ex_mem_valid` = 0) | No request, no stall, no forward. |
| 8.20 | Reset while a request is pending | Synchronous reset clears the FSM and the tracker. The DTCM and the bridge must also be reset in the same cycle. |
| 8.21 | Instruction with an earlier exception (for example illegal) | No request. The exception passes on to WB. |
| 8.22 | M-mode code with MPRV = 1 | PMP checks use the privilege in MPP, not the current mode. |

---

## 9. Verification checklist

### 9.1 Directed tests

- [ ] Every load type (LB, LH, LW, LBU, LHU) at every offset (0-3), DTCM and SRAM, with data that has the sign bit set
      and clear.
- [ ] Every store type (SB, SH, SW) at every offset, DTCM and SRAM; read back and check that neighbouring bytes did
      not change.
- [ ] All split cases from the table in 4.2, loads and stores.
- [ ] Back-to-back loads, back-to-back stores, store then load to the same address, load-use.
- [ ] AHB wait states 0 to 15 and exactly 16 (timeout).
- [ ] `HRESP` error on load, store, split part 1, split part 2.
- [ ] Split crossing regions, split to peripherals, wrap-around at 0xFFFF_FFFC.
- [ ] Trap or interrupt in every FSM state (check that no request is dropped and no extra request is sent).
- [ ] Every AMO op, LR/SC success, SC fail (no LR, wrong address, after an interrupt, after `mret`),
      atomic to peripherals, misaligned atomic.
- [ ] PMP: each region mode (OFF, TOR, NA4, NAPOT), U and M mode, MPRV, split where only part 2 fails.

### 9.2 Assertions (SVA, SystemVerilog Assertions, in the RTL or a bind file)

- [ ] OBI: `data_req && !data_gnt |=> data_req && $stable({data_addr, data_we, data_be, data_wdata, data_lock})`.
- [ ] OBI: `data_rvalid` only when `pend_q` = 1 (no answer without a request).
- [ ] At most 1 pending answer: never `pend_q && data_req && data_gnt && !data_rvalid`.
- [ ] `data_be` is never 0000 and is always a run of neighbouring 1s.
- [ ] `data_addr[1:0]` is always 00.
- [ ] No request when `ex_mem_exc_valid`, `flush_mem` (in IDLE) or `!ex_mem_valid`.
- [ ] `lsu_busy` is 0 whenever the controller takes an interrupt.
- [ ] Reset: after `rst_n` goes low, FSM = IDLE and `pend_q` = 0 on the next cycle.
- [ ] `data_lock` is 1 on both the read and the write of an AMO and 0 after.

### 9.3 Coverage

- [ ] Cross of {load type, store type} × offset × {DTCM, SRAM}.
- [ ] Every FSM state and every arrow in both diagrams of section 5.
- [ ] Every cause in section 7, from every source.
- [ ] Wait states 0, 1, 15, 16.
- [ ] Response with error on part 1 and on part 2.

### 9.4 System-level checks

- [ ] RISC-V architecture tests (riscv-arch-test) for RV32I loads/stores, M and A. The misaligned tests must be
      run in "hardware supports misaligned" mode.
- [ ] Compare against a reference model (for example Spike) with random load/store programs.
- [ ] Fault injection: flip 1 and 2 bits in the DTCM and check correction, `data_err` and the safety island alarm.
- [ ] Formal check of the OBI rules on the LSU port (for example with SymbiYosys).

---

## 10. Open items

| # | Item | Why it matters | Who / when |
|---|---|---|---|
| 1 | **Memory map** (base addresses of ITCM, DTCM, SRAM, peripherals) | Needed for the region decode and the parameters in 3.1. | Team, before RTL |
| 2 | **Pipeline register agreement** with EX and WB owners: the field list in 3.3 / 3.4, `wb_sel` encoding, how earlier exceptions travel (`ex_mem_exc_*`). This document proposes that the LSU owns its response tracker (4.5) and the pipeline registers carry only the fields in 3.3 / 3.4. | EX, MEM and WB must use the same names and widths. | Stage owners |
| 3 | **Block diagram update**: PMP Check and Atomics Unit are now in v1 (draw them solid, not dashed); load data goes from the Load Aligner to the WB write mux in the WB cycle, not into the MEM/WB register; the response tracker and the two stall outputs should be drawn. | Keep the drawing and the text the same. | Mohamed |
| 4 | **Can the LSU read the ITCM?** (constant tables placed with the code, or writing code at boot) | If yes, the demux needs an ITCM branch and the ITCM needs a second port or arbitration. | Team |
| 5 | **ECC scrubbing**: should a corrected 1-bit error be written back automatically? | Without it, a second flip in the same word becomes an uncorrectable 2-bit error. | Safety owner |
| 6 | **Ending a hung AHB transfer**: the bridge reports an error after 16 cycles, but the AHB-Lite slave still holds the bus. The bus fabric needs its own timeout or a default slave. | Otherwise the next bus access hangs. | Bus owner |
| 7 | **PMP timing**: is the check in MEM fast enough for 100 / 200 MHz? Fallback: move it to the end of EX. | Clock target. | After first synthesis |
| 8 | **Peripheral access sizes**: do APB peripherals accept byte and half-word accesses, or words only? | If words only, SB/SH to peripherals should fault. | Peripheral owners |
| 9 | **Load to store-data forwarding** (DOC-11-ID rule H8) | Saves 1 cycle in copy loops; adds a mux in MEM. | After v1 |
| 10 | **ECC on the SRAM**? | If yes, the SRAM controller needs the same RMW for byte writes. | Team |
| 11 | **DMA and LR/SC**: should a DMA write to the reserved word clear the reservation? | Today it does not (8.17). | After v1 |
| 12 | **WCET table**: worst-case wait states for every AHB slave. | Needed by real-time software. | Bus and peripheral owners |

---

## References

| Document | Used for |
|---|---|
| RISC-V Unprivileged ISA, version 20250508 | Loads, stores, misaligned rules, A extension |
| RISC-V Privileged Architecture, version 20250508 | Exception causes, priority, `mtval` for split accesses, PMP, MPRV |
| OpenHW Group, OBI (Open Bus Interface) specification v1.x | Data port handshake rules (3.9, 5.1) |
| Arm AMBA 3 AHB-Lite Protocol Specification (IHI 0033) | Bridge behaviour, `HREADY`, `HRESP`, `HMASTLOCK` |
| OpenHW CV32E40P and CV32E40S user manuals and RTL (`cv32e40p_load_store_unit.sv`) | Request/response split across stages, misaligned split |
| lowRISC Ibex RTL (`ibex_load_store_unit.sv`) | Misaligned handling, word address + byte enables |
| lowRISC OpenTitan `prim_secded_39_32` | SECDED encoder and decoder |
| DOC-11-ID ([ID (Decode) Stage Specification](<../id-stage/ID (Decode) Stage Specification.md>)) | Load-use stall (H2), forwarding paths |

## Revision history

| Version | Date | Author | Change |
|---|---|---|---|
| 0.1 | 2026-12-16 | Mohamed Emadeldin | Header, scope, section 1 |
| 0.2 | 2026-12-16 | Mohamed Emadeldin | Plain-language rewrite, glossary, section 2 |
| 0.3 | 2026-12-16 | Mohamed Emadeldin | Sections 3 to 10 (first draft for review) |
| 0.4 | 2026-12-18 | Mohamed Emadeldin | 1.1 restyled; PMP and atomics moved into v1 in all sections |

## Review and approval

| Reviewer | Date | Result |
|---|---|---|
