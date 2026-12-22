# IP/System Requirements Specification

```
Title: IP/System Requirements Specification
Document ID: DOC-02
Version: 0.3
Status: Draft
Owner: TBD
Reviewers: TBD
Approver: TBD
Applicable IP version/configuration: baseline v0 (RV-RT core, v1 RTL release)
Last updated: 2026-12-21
Related documents: DOC-01, DOC-03, DOC-13, README.md (RV-RT overview),
                   DOC-11-IF, DOC-11-ID, DOC-11-EX, DOC-11-MEM, DOC-11-WB (stage specs),
                   DOC-11-CTRL (pipeline controller spec),
                   baseline_spec_working_sheet.xlsx, assumptions-risks.csv
```

This is the single authoritative requirements baseline. Every requirement also gets a row in the traceability matrix
in [05-verification-validation](../05-verification-validation/) (not created yet).

## Words and short forms used in this document

Every short form is also spelled out the first time it appears in the text.

| Short form | Stands for | What it means here |
|---|---|---|
| RV-RT | RISC-V Real-Time | The name of our core. |
| SoC | System on Chip | The whole chip: the core plus memories, bus, peripherals and the safety island. |
| ISA | Instruction Set Architecture | The "language" of instructions the core understands. |
| RV32IMAC | RISC-V 32-bit, with I, M, A, C extensions | I = base integer instructions, M = multiply/divide, A = atomic instructions, C = compressed 16-bit instructions. |
| Zfinx | Floating point in integer registers | Single-precision float instructions that use the normal x registers, with no separate float register file. |
| Zicsr | (RISC-V extension) | Instructions that read and write CSRs. |
| Zifencei | (RISC-V extension) | The FENCE.I instruction, which makes newly written code visible to instruction fetch. |
| Zicntr | (RISC-V extension) | Read-only counters for cycles, retired instructions and time. |
| CSR | Control and Status Register | Special registers such as `mstatus`, `mcause`, `mtval`, `pmpcfg`. |
| M / U mode | Machine mode / User mode | The two privilege levels of the core. M is the most trusted. |
| IF, ID, EX, MEM, WB | Instruction Fetch, Instruction Decode, Execute, Memory, Write Back | The 5 pipeline stages. |
| PMP | Physical Memory Protection | A set of address ranges ("regions"), each with read/write/execute rights, checked on every access. |
| CLIC | Core-Local Interrupt Controller | The RISC-V interrupt controller for microcontrollers: vectored, with per-interrupt priority levels. |
| PLIC | Platform-Level Interrupt Controller | The RISC-V interrupt controller for multicore application chips. Not used here. |
| IRQ | Interrupt Request | A signal that asks the core to stop and run an interrupt handler. |
| TCM | Tightly Coupled Memory | Memory wired directly to the core (not on the shared bus), with a fixed 1-cycle access time. |
| ITCM / DTCM | Instruction / Data Tightly Coupled Memory | The TCM that holds code (128 KB) and the TCM that holds data (64 KB). |
| SRAM | Static Random Access Memory | Here: the 256 KB shared on-chip memory on the bus. |
| QSPI | Quad Serial Peripheral Interface | A 4-wire serial link to the external flash chip that holds the program. |
| ECC | Error Correcting Code | Extra bits stored with each word so memory errors can be found and fixed. |
| SECDED | Single Error Correct, Double Error Detect | The ECC we use: fixes any 1 wrong bit, detects (but cannot fix) 2 wrong bits. |
| AMO | Atomic Memory Operation | One instruction that reads memory, does a math or logic step, and writes back with nothing else in between. |
| LR / SC | Load-Reserved / Store-Conditional | A pair of atomic instructions: LR reads and "reserves" an address, SC writes only if the reservation is still valid. |
| AHB-Lite | Advanced High-performance Bus, Lite version | The Arm on-chip bus (AMBA family) that connects the core to SRAM and peripherals. |
| APB | Advanced Peripheral Bus | A slower, simpler Arm bus for peripherals, reached through an AHB to APB bridge. |
| OBI | Open Bus Interface | A simple request/grant/response protocol from the OpenHW Group, used for the core's data port. |
| DMA | Direct Memory Access | A block that copies data between memory and peripherals without the core. |
| CAN-FD | Controller Area Network with Flexible Data rate | The standard car network bus (faster version). |
| UART, SPI, I2C, GPIO, PWM, ADC | Universal Asynchronous Receiver-Transmitter, Serial Peripheral Interface, Inter-Integrated Circuit, General-Purpose Input/Output, Pulse Width Modulation, Analog-to-Digital Converter | Standard microcontroller peripherals. |
| INT8 MAC | 8-bit integer Multiply-Accumulate | The basic operation of a small neural-network or image-filter accelerator. |
| MIPI CSI-2 | Mobile Industry Processor Interface, Camera Serial Interface 2 | The standard serial link used by car and phone cameras. |
| AES | Advanced Encryption Standard | Standard block cipher for encrypting data. |
| SHA-256 | Secure Hash Algorithm, 256-bit | Makes a short "fingerprint" of a firmware image; used by secure boot. |
| TRNG / OTP | True Random Number Generator / One-Time Programmable memory | Not in v1. |
| RTOS | Real-Time Operating System | Here: FreeRTOS. |
| WCET | Worst-Case Execution Time | The longest time a piece of code can take. Real-time software needs it to be known. |
| ECU | Electronic Control Unit | A small computer in the car that controls one job (brakes, motor, airbag). |
| MCU | Microcontroller Unit | One modest processor with its own memory and I/O on one chip. |
| ASIL | Automotive Safety Integrity Level | The safety level from ISO 26262, from A (lowest) to D (highest). |
| SEooC | Safety Element out of Context | A part designed for safety before the exact car is known, with written assumptions of use. |
| FTTI | Fault Tolerant Time Interval | How long a fault can exist before it becomes dangerous. |
| ISO 26262 / ISO/SAE 21434 | (standards) | Car functional safety / car cybersecurity engineering. |
| AEC-Q100 Grade 1 | (standard) | Car chip qualification for -40 °C to +125 °C ambient (about 150 °C inside the silicon). |
| PDK | Process Design Kit | The foundry's rules and cell libraries used to lay out the chip (open PDK here). |
| RTL | Register Transfer Level | The hardware description code (our SystemVerilog). |
| GDS / GDSII | Graphic Design System II | The final chip layout file. |
| DRC / LVS | Design Rule Check / Layout Versus Schematic | Layout sign-off checks. |
| SVA | SystemVerilog Assertions | Checks written in the RTL that fail the simulation when a rule is broken. |
| FPGA | Field-Programmable Gate Array | A reprogrammable chip we use to run the design before silicon. |
| JTAG | Joint Test Action Group | The standard debug cable interface. |
| µs | microsecond | One millionth of a second (100 cycles at 100 MHz). |
| v1 | Version 1 | The first RTL release. |

## Scope and exclusions

### What this document covers

| Covered | Notes |
|---|---|
| **The RV-RT core** | ISA, pipeline, privilege, interrupts, memory access, timing. These are the main requirements. |
| **The SoC around the core** | Memories, bus, peripherals, safety island, security blocks, camera path. Written at block level only; each block's own spec will add detail. |
| **The project flow** | Verification, FPGA prototype and open-source RTL-to-GDS deliverables. |

### Target system (the context every requirement assumes)

| Item | Value |
|---|---|
| Product class | **MCU-class ECU** (brakes, airbag, motor control) with light camera functions (lane and traffic-sign detection) |
| Mounting | **Engine bay**, AEC-Q100 **Grade 1** (-40 °C to +125 °C ambient) |
| Performance class | Similar to an Arm Cortex-M4: one in-order core |
| Software | **Bare-metal** and **FreeRTOS** |
| Safety concept | Main core designed toward **ASIL B**; a hardware **safety island** watches it and is designed toward **ASIL D**. Sold as an SEooC (general-purpose chip with written assumptions of use). |
| Clock | **100 MHz** baseline, 200 MHz stretch |

### What is out of scope

| Excluded | Why |
|---|---|
| Chip fabrication | Open-source flow ends at a GDSII layout. |
| Formal ISO 26262, ISO/SAE 21434 or AEC-Q100 **certification** | We follow the standards' requirements but do not certify. We say "designed toward", never "certified". |
| **Branch prediction** and any **speculative execution** | Removed by the team (2026-12-15) for timing predictability and to avoid speculative side channels. |
| Data cache on the core | TCMs give fixed timing; a data cache does not. |
| Separate floating-point register file (F extension) | Zfinx is used instead. |
| Bit-manipulation extensions (Zba, Zbb, Zbs) | Not chosen for v1. |
| Supervisor, hypervisor modes, virtual memory (MMU) | Not needed on an MCU. |
| TRNG and OTP key storage | Not in v1 (security baseline is secure boot + AES + SHA-256). |
| Lockstep core in the safety island | The island is hardware only (no processor). |
| Automotive Ethernet, LIN, second CAN-FD channel | Not chosen for v1. |
| Analog blocks (on-chip ADC, MIPI analog PHY) | Not practical in the open flow; the chip has an ADC interface and uses a board PHY on the FPGA. |

### ⚠️ Important notes
- **Owner of every requirement is TBD** until the team assigns roles. The `Owner` column is left out of the tables below for that reason.
- **Applicability:** a requirement applies to all supported configurations unless its text says otherwise.
- The **baseline spec working sheet** (`baseline_spec_working_sheet.xlsx`) is older than the 2026-12-11 decisions (it still shows branch prediction, AXI4, 16 PMP regions, a lockstep island core, TRNG/OTP). **Where the two differ, this document wins.**

## How to write a requirement

One testable obligation per requirement, with measurable conditions (no bare "low power" or "high performance"). PPA requirements name the platform, configuration, workload, tool flow and measurement stage. ID prefixes: `REQ-ISA`, `REQ-BOOT`, `REQ-IRQ`, `REQ-MEM`, `REQ-BUS`, `REQ-SAF`, `REQ-SEC`, `REQ-PER`, `REQ-VIS`, `REQ-PPA`, `REQ-DBG`, plus `REQ-CORE` (pipeline behavior) and `REQ-TST` (testability and integration), added in v0.2.

```
ID: REQ-BOOT-001
Statement: On release of core reset, the first instruction-fetch request shall use the configured RESET_VECTOR address.
Source/parent: DOC-01
Rationale: Enables deterministic boot integration.
Owner: TBD
Priority: Must
Applicability: All supported configurations.
Verification method: Directed simulation and assertions.
Acceptance criteria: The first accepted fetch request has address RESET_VECTOR for each tested configuration.
```

### How to read the tables below

To keep the document easy to scan, the requirements are written as **table rows** instead of one block each. Each row
has the same fields as the block above:

| Column | Block field |
|---|---|
| **ID** | ID |
| **Requirement** | Statement |
| **Why** | Rationale |
| **Pri.** | Priority: **Must** (v1 fails without it), **Should** (wanted in v1, can slip with a reason), **Could** (nice to have, after v1 is fine) |
| **Check** | Verification method: **Sim** = directed simulation, **SVA** = assertions, **Comp** = RISC-V compliance tests, **Cov** = coverage, **FPGA** = run on the board, **Syn** = synthesis / static timing report, **Insp** = review of a document or the RTL, **FI** = fault injection |
| **Pass when** | Acceptance criteria |
| **Src** | Source/parent: **D** = team decision (2026-12-11 spec night, or later, dated), **RM** = README.md (RV-RT), **MEM** = MEM stage spec (DOC-11-MEM), **ID** = ID stage spec (DOC-11-ID), **RP** = research points / "Omda's answers" (2026-12-10), **PD** = project description |

**TBD** in a cell means the number is not decided yet; the requirement still stands, and the number will be filled
in before the requirement is verified.

## Functional

### Pipeline and execution

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-CORE-001 | The core **shall** be a **single-issue, in-order, 5-stage** pipeline (IF, ID, EX, MEM, WB). | In-order execution is predictable and small, so WCET can be computed. | Must | Insp, Sim | RTL has 5 stages; retired-instruction order always equals program order in the simulation trace. | D, RM |
| REQ-CORE-002 | The core **shall not** use branch prediction or speculative execution. Fetch is sequential; a taken branch or jump flushes the younger instructions. | Timing predictability; no speculative side channels. | Must | Insp, SVA | No predictor tables in RTL; an assertion shows no instruction after a taken branch reaches EX before the branch resolves. | D (2026-12-15) |
| REQ-CORE-003 | Branches and jumps **shall** be resolved in **EX**, with a fixed taken-branch penalty of **2 cycles**, or **3 cycles** when the target is a 32-bit instruction that is not word-aligned, and **0 cycles** when not taken. | A fixed penalty is needed for the timing model. | Must | Sim | Measured penalty is exactly 2 / 3 / 0 cycles, as stated, for every branch and jump type. | RM, ID, IF (decision D1) |
| REQ-CORE-004 | The core **shall** forward results to dependent instructions so that only a **load followed by a use** of its result stalls, and that stall **shall** be **1 cycle**. This covers data dependencies only: multi-cycle instructions (REQ-CORE-005) also hold the pipeline while they run, and a status CSR instruction takes 4 cycles (ID spec 8.5). | Keeps the pipeline fast and the stall rules simple. | Must | Sim, Cov | All dependency pairs in a directed test match the expected cycle counts. | ID |
| REQ-CORE-005 | Every multi-cycle instruction (divide, multiply if multi-cycle, Zfinx operations, AMO, misaligned access) **shall** have a **documented worst-case cycle count**: multiply **1**, divide and remainder **33** (fixed), Zfinx **2**, FDIV.S and FSQRT.S **at most 19** (Zfinx values to be confirmed after synthesis). Loads, stores and atomics: MEM spec table (section 1.5). | Real-time software needs a bound for every instruction. | Must | Insp, Sim | The instruction timing table exists, and simulation never exceeds it. | RM |
| REQ-CORE-006 | A long instruction **shall not** delay interrupt entry beyond the limit in REQ-IRQ-002 (for example, the divider is interruptible or short enough). | Interrupt latency must stay bounded. | Must | Sim | Worst-case IRQ latency with a divide in flight is within REQ-IRQ-002. | RP |
| REQ-CORE-007 | The core **shall** produce the same cycle count for the same code, data placement and interrupt pattern on every run (no hidden state that changes timing). | Determinism is the main goal of RV-RT. | Must | Sim | Repeated runs of the timing benchmarks give identical cycle counts. | RM |

### Memory access (load/store unit)

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-MEM-001 | **Misaligned** loads and stores **shall** be handled in **hardware** (split into two aligned accesses when they cross a word), not trapped. **Exception:** any misaligned access to the **peripheral** range **shall** give an **access fault**. | Software never needs a trap handler for misaligned data. | Must | Sim, Cov | Every size × offset combination in memory gives the right data; no misaligned trap is raised; misaligned peripheral accesses give cause 5 / 7. | MEM (D1) |
| REQ-MEM-002 | **Misaligned atomic** instructions **shall** raise an address-misaligned exception. | The atomic must be one indivisible access. | Must | Sim | Misaligned LR/SC/AMO trap with the correct cause and `mtval`. | MEM (D3) |
| REQ-MEM-003 | A load or store to the **DTCM** **shall** cause **no stall** when aligned and word-sized (request in EX, answer in MEM); the cycle counts for other cases **shall** match the MEM spec table (section 1.5). | Fixed local-memory latency. | Must | Sim | Measured cycles match the table for every case. | MEM, RM |
| REQ-MEM-004 | A load or store over **AHB-Lite** **shall** stall while the slave is not ready and **shall** report an **access fault** if the slave returns an error or does not answer within **16 cycles**. | The core must never hang on a broken peripheral. | Must | Sim | Error and timeout cases give load/store access fault (cause 5 / 7). | MEM (D4) |
| REQ-MEM-005 | A **2-bit (uncorrectable) memory error** on a load **shall** raise a load access fault and be reported to the safety island. | Corrupted data must never be used silently. | Must | Sim, FI | Injected 2-bit error gives the fault and the island sees the error event. | MEM, D |

### ⚠️ Important notes
- The **memory map** is **not decided yet**. The IF spec **proposes** addresses for the ITCM, boot ROM and flash; DTCM, SRAM and peripherals are still open. Requirements use names, not numbers, until the map is approved.
- **Load-to-store-data forwarding** is left for after v1 (MEM open item 9); it is not a requirement.

## ISA, privilege and debug

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-ISA-001 | The core **shall** implement **RV32I** (32-bit, 32 integer registers, XLEN = 32). | Base of every RISC-V core. | Must | Comp | All RV32I compliance tests pass. | D, RM |
| REQ-ISA-002 | The core **shall** implement the **M** extension (multiply and divide). | Control loops multiply and divide constantly. | Must | Comp | All M compliance tests pass. | D |
| REQ-ISA-003 | The core **shall** implement the **A** extension: LR.W, SC.W and all 9 AMO*.W instructions, in v1. | FreeRTOS locks and queues; safe shared data with interrupts and DMA. | Must | Comp, Sim | All A compliance tests pass; LR/SC reservation rules in the MEM spec hold. | D (2026-12-18), MEM |
| REQ-ISA-004 | The core **shall** implement the **C** extension (16-bit compressed instructions). | About 25 to 30 % smaller code, so smaller ITCM and flash. | Must | Comp | All C compliance tests pass. | D |
| REQ-ISA-005 | The core **shall** implement **Zfinx** (single-precision float using the integer registers). | Float support without a separate register file. | Must | Comp | All Zfinx compliance tests pass. | D |
| REQ-ISA-006 | The core **shall** implement **Zicsr** and **Zifencei**. | Needed for CSRs, interrupts, the RTOS and code loading. | Must | Comp | Compliance tests for both pass. | D |
| REQ-ISA-007 | The core **should** implement **Zicntr** (cycle, instret, time counters). | Needed to measure timing and prove the latency targets. | Should | Comp, Sim | Counters count correctly in tests. | RP |
| REQ-ISA-008 | Illegal or unsupported instructions **shall** raise an **illegal-instruction exception** (cause 2). | Safe behavior on bad code. | Must | Sim, Cov | Every unused encoding in the decoder tests traps. | ID |
| REQ-ISA-009 | The core **shall** support **Machine (M)** and **User (U)** privilege modes, and no other mode. | U mode isolates tasks from the RTOS and from each other. | Must | Comp, Sim | Privilege tests pass; S-mode CSRs are not present. | D |
| REQ-ISA-010 | The core **shall** implement **PMP** with **8 regions**, checked on every load, store and instruction fetch. | Isolates safety tasks and blocks forbidden accesses. | Must | Comp, Sim | PMP compliance tests pass; a denied access gives an access fault. | D (2026-12-18), MEM |
| REQ-ISA-011 | A data access denied by PMP **shall not** reach memory or a peripheral (the check happens before the request). For a split access, **both** addresses **shall** be checked. | Some peripheral reads change state; a forbidden read must not touch them. | Must | SVA | No bus request is seen for any denied access. | MEM (D4) |
| REQ-DBG-001 | The core **should** support the **RISC-V Debug Specification** over **JTAG** (halt, resume, single step, register and memory access), working with OpenOCD. Version: TBD. | Needed for FPGA bring-up. | Should | FPGA | GDB/OpenOCD can halt, step and read memory on the board. | RM |
| REQ-DBG-002 | Debug access **should** be lockable for production use. Mechanism: TBD. | Security: an open debug port is an attack path. | Should | Sim | With the lock set, the debug module refuses access. | RP |

### ⚠️ Important notes
- **No Zb\* bit-manipulation** and no **F** extension in v1 (see scope).
- `misa` and the other ID CSRs must list exactly the extensions above.

## Interfaces and configurability

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-BUS-001 | The core's data port **shall** use an **OBI**-style request/grant/response interface, followed by an address demux, a private DTCM port, a port to the **ITCM and boot ROM**, and an **OBI to AHB-Lite bridge**. | Keeps the DTCM private (fixed timing) and the LSU simple. | Must | Insp, Sim | RTL matches the MEM spec structure; protocol assertions pass. | MEM (D5) |
| REQ-BUS-002 | The system bus **shall** be **AHB-Lite**; slow peripherals **shall** sit on **APB** behind an AHB to APB bridge. | Simple, small, well known. | Must | Insp, Sim | Bus protocol checkers report no violations in system tests. | D |
| REQ-BUS-003 | Bus arbitration **shall** be **bounded**: the core has the highest priority, and the camera DMA's bandwidth **should** be limited. | Heavy camera traffic must not delay safety code without limit. | Must | Sim | Worst-case core wait under full DMA load is within the WCET table. | RP |
| REQ-BUS-004 | The bus fabric **shall** end a hung transfer (default slave or fabric timeout) so the next access does not hang. | The bridge timeout alone does not free the bus. | Must | Sim | After a slave that never answers, the next access completes. | MEM (open 6) |
| REQ-BUS-005 | The **worst-case wait states** of every AHB/APB slave **shall** be documented. | Real-time software needs them for WCET. | Must | Insp | WCET table complete and matches simulation. | MEM (open 12), RM |
| REQ-MEM-010 | The SoC **shall** have **128 KB ITCM** and **64 KB DTCM**, each with a fixed **1-cycle** access. | Fixed timing for code and data. | Must | Insp, Sim | Sizes in RTL parameters; 1-cycle access in simulation. | D |
| REQ-MEM-011 | The SoC **shall** have **256 KB shared SRAM** on the bus (camera buffers, DMA). | Holds one 640×360 grayscale frame (about 225 KB). | Must | Insp | Size in RTL. | D |
| REQ-MEM-012 | The SoC **shall** have a **QSPI flash controller** with a small **instruction cache (4 KB, 2-way)** for code that runs from external flash. | Open PDKs have no on-chip flash. | Must | Sim, FPGA | Code runs from external flash through the cache on the board. | D |
| REQ-MEM-013 | Time-critical code (interrupt handlers, RTOS kernel) **shall** be able to run entirely from ITCM/DTCM, with no cache or bus access in its path. | The cache adds variable timing. | Must | Insp, FPGA | Linker script places these sections in TCM; latency tests pass. | RM |
| REQ-MEM-014 | Sizes and base addresses of memories **should** be **parameters** of the RTL. | Lets us shrink memories if the area is too big (for example SRAM to 128 KB). | Should | Insp | Changing a parameter builds and passes smoke tests. | RP |
| REQ-TST-001 | The core **shall** define interfaces for: instruction memory, data memory, interrupts, timer, clock and reset, debug, and PMP/CSR configuration, listed in the Interface Control Document. | Integration needs one place to look. | Must | Insp | Interface document lists every core port. | RM |

### ⚠️ Important notes
- **Decided 2026-12-21:** the LSU can read and write the **ITCM** and read the **boot ROM** and the **flash**. Boot code needs this to copy the program into the ITCM.
- **Open:** do APB peripherals accept byte and half-word accesses, or words only? (MEM open item 8.)

## Performance, power and area

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-PPA-001 | The SoC **shall** meet timing at **100 MHz** on the open PDK at its **slowest, hottest** corner after place and route. | Baseline clock; engine-bay heat makes the chip slower. | Must | Syn | Sign-off static timing report shows no negative slack at 100 MHz. | D |
| REQ-PPA-002 | The core **should** meet **200 MHz** at the same corner. | Stretch target. | Could | Syn | Same as above at 200 MHz. | D |
| REQ-PPA-003 | The design **shall** run at **100 MHz** (or the board's best achievable, documented) on the target FPGA. | FPGA demo. | Must | FPGA | Bitstream meets timing; demo runs. | PD |
| REQ-PPA-004 | The core **should** reach **1.2 to 1.5 CoreMark/MHz** with code and data in TCM. | Cortex-M4 class. | Should | Sim, FPGA | CoreMark score in that range. | RP |
| REQ-PPA-005 | Silicon **area** **shall** be reported per block after place and route. Target: TBD. | Small area is a project goal. | Must | Syn | Area report per block exists. | PD |
| REQ-PPA-006 | **Active power** **shall** be reported for a defined workload. Target: TBD. | Low power is a project goal. | Must | Syn | Power report with workload named. | PD |
| REQ-PPA-007 | The core **should** support **WFI** (wait for interrupt) sleep with the core clock gated. | Lower power when idle. | Should | Sim | Core clock stops in WFI and restarts on an interrupt. | RP |

### ⚠️ Important notes
- Open PDK cell libraries are **not characterised up to 150 °C** junction. We sign off at the PDK's hottest corner and **report the gap**; we do not claim Grade 1 timing.
- Every PPA number must name the platform, configuration, workload, tools and stage (synthesis or after routing).

## Reset, boot, exceptions and interrupts

### Reset and boot

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-BOOT-001 | On release of core reset, the first instruction-fetch request **shall** use the configured `RESET_VECTOR` address (the `boot_addr_i` input in the IF spec). | Deterministic boot integration. | Must | Sim, SVA | First accepted fetch has address `RESET_VECTOR` for each tested configuration. | DOC-01 |
| REQ-BOOT-002 | After reset, the core **shall** be in **M mode** with interrupts disabled and all CSRs at their spec reset values. | Known start state. | Must | Sim | CSR values after reset match the privileged spec and our CSR table. | RM |
| REQ-BOOT-003 | The `RESET_VECTOR` **shall** point to an **immutable boot ROM**. | Start of the secure boot chain. | Must | Insp | Memory map shows reset vector in ROM. | D |

### Exceptions

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-IRQ-010 | Exceptions **shall** be **precise**: the trapping instruction and all younger ones have no effect, all older ones complete. | Software can recover or report. | Must | Sim, SVA | No register or memory write from the trapping or a younger instruction. | RM |
| REQ-IRQ-011 | `mcause` and `mtval` **shall** follow the RISC-V privileged spec, including the MEM spec rules for split accesses. | Handlers must know what went wrong. | Must | Comp, Sim | Values match the spec in every exception test. | MEM |
| REQ-IRQ-012 | When one instruction has more than one exception, the **priority** of the RISC-V privileged spec **shall** be used. | Standard behavior. | Must | Sim | Directed tests with two faults give the right cause. | MEM |

### Interrupts

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-IRQ-001 | Interrupts **shall** use a **CLIC** with **vectored** entry, **priority levels**, **preemption** and **nesting**. Proposed: 64 sources, 16 levels (to confirm). | Fast, prioritized interrupt entry, like the Cortex-M NVIC. | Must | Sim | Vectoring, priority, preemption and nesting tests pass. | D, RP |
| REQ-IRQ-002 | Worst-case **interrupt entry latency** (from the IRQ line rising to the first handler instruction in EX) **shall** be **≤ 100 cycles** (1 µs at 100 MHz), with handler code and stack in TCM. | Airbags, brakes and motors must react within microseconds. | Must | Sim | Worst-case measured latency over the latency test set ≤ 100 cycles, backed by analysis. | D, RM |
| REQ-IRQ-003 | Typical interrupt entry latency **should** be **≤ 20 cycles**. | Competitive with Cortex-M4 (12 cycles). | Should | Sim | Average over the latency test set ≤ 20 cycles. | RP |
| REQ-IRQ-004 | Interrupt **return latency** and **latency jitter** **shall** be measured and documented. Targets: TBD. | KPIs in the README. | Must | Sim | Numbers in the timing document. | RM |
| REQ-IRQ-005 | A taken interrupt or trap **shall** clear any **LR reservation**. | Required for correct LR/SC with interrupts. | Must | Sim | SC after an interrupt between LR and SC fails. | MEM (D3) |
| REQ-IRQ-006 | The SoC **shall** provide a RISC-V **machine timer** (64-bit `mtime` / `mtimecmp`) for the RTOS tick. | FreeRTOS needs a tick. | Must | Sim | Timer interrupt fires when `mtime` ≥ `mtimecmp`. | RM |

### ⚠️ Important notes
- **Measured maximum latency is not a proven bound.** REQ-IRQ-002 needs analysis (the timing model) plus measurement.
- The FreeRTOS port needs changes for the CLIC; that is software work tracked separately.

## Safety

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-SAF-001 | The **ITCM** and **DTCM** **shall** use **SECDED ECC** (39 bits stored per 32-bit word): 1-bit errors corrected, 2-bit errors detected. | Memories are the most likely place for bit flips. | Must | Sim, FI | Injected 1-bit errors are corrected; 2-bit errors are detected and reported. | D, MEM (D2) |
| REQ-SAF-002 | Byte and half-word stores to an ECC memory **shall** use read-modify-write so the check bits stay correct. | ECC covers the whole word. | Must | Sim | After SB/SH, a full-word read has no ECC error. | MEM (D2) |
| REQ-SAF-003 | Every corrected (1-bit) and uncorrected (2-bit) memory error and every bus error **shall** be reported to the **safety island**. | Central fault collection. | Must | Sim, FI | Island error log records each injected event. | D |
| REQ-SAF-004 | The SoC **shall** have a hardware-only **safety island** (no processor) with: a **watchdog** on the main core, **ECC and bus error collection**, a **fault state machine** and a **safe-state output pin**. | Guardian that can stop the main core (ASIL decomposition). | Must | Sim, FI | Each fault type drives the FSM to the safe state and raises the pin. | D |
| REQ-SAF-005 | The safety island **shall** detect and signal a main-core fault within **1 ms** (assumed system FTTI ≥ 10 ms). | Fault must be handled before it becomes dangerous. | Must | Sim, FI | Time from injected fault to safe-state pin ≤ 1 ms. | RP |
| REQ-SAF-006 | The safety island **should** have its own clock source, reset and power domain, independent of the main core. Implementation: TBD. | One fault must not break both the core and its watchdog. | Should | Insp | Independence shown in the design and the dependent-failure notes. | RP |
| REQ-SAF-007 | In the safe state, outputs **shall** be driven to their safe values and the main core **shall** be held in reset until the system releases it. | Defined safe state for the SEooC. | Must | Sim | Safe-state test checks outputs and reset. | RP |
| REQ-SAF-008 | Fault-injection tests **should** cover the ECC, watchdog, bus timeout and safe-state paths (after functional sign-off). | Proves the safety mechanisms work. | Should | FI | Fault-injection report lists detection results per mechanism. | PD |
| REQ-SAF-009 | **ECC scrubbing** (writing back corrected data) and **ECC on the shared SRAM** are **open**; decision TBD. | A second flip in the same word becomes uncorrectable. | Could | — | Decision recorded. | MEM (open 5, 10) |

### ⚠️ Important notes
- Assumptions of use for the SEooC (external power chip with its own watchdog, FTTI ≥ 10 ms, software runs start-up self-tests) are in `assumptions-risks.csv`.
- We say **"designed toward ASIL B / ASIL D"**, never "certified".

## Security

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-SEC-001 | The SoC **shall** perform **secure boot**: the boot ROM checks the firmware image before running it and refuses an image that fails the check. | ISO/SAE 21434 and UNECE R155/R156 expect only trusted firmware to run. | Must | Sim, FPGA | A good image boots; a changed image is refused. | D |
| REQ-SEC-002 | The SoC **shall** have a hardware **SHA-256** engine. | Fast firmware fingerprint for secure boot. | Must | Sim | Known-answer test vectors pass. | D |
| REQ-SEC-003 | The SoC **shall** have a hardware **AES** engine. Key size and modes: TBD. | Encrypting data and messages. | Must | Sim | Known-answer test vectors pass. | D |
| REQ-SEC-004 | The trusted reference for secure boot (public key or its hash) **shall** be stored where software cannot change it. Without OTP in v1, this is the boot ROM (to confirm). Signature scheme: TBD. | The chain of trust needs a fixed root. | Must | Insp | Design review shows the root cannot be written. | D |
| REQ-SEC-005 | U-mode code **shall not** be able to access M-mode-only memory or peripherals when PMP is configured to deny it. | Task isolation (also needed for safety). | Must | Sim | Denied accesses fault in directed tests. | D |
| REQ-SEC-006 | The core **shall** have no speculative execution (see REQ-CORE-002). | Removes speculative side-channel attacks. | Must | Insp | — | D (2026-12-15) |

### ⚠️ Important notes
- **Not in v1:** TRNG, OTP key storage, signature-verify engine (ECDSA), A/B firmware slots with rollback counter. Revisit with the security owner.

## Peripherals and vision (SoC level)

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-PER-001 | The SoC **shall** include: **UART**, **GPIO**, **SPI**, **I2C**, general-purpose **timers**, **PWM**, an **ADC interface**, **1 × CAN-FD** and a **DMA** controller. Counts and channels: TBD. | Standard ECU I/O and car network. | Must | Sim, FPGA | Each peripheral passes its directed test; UART and GPIO work on the board. | D |
| REQ-PER-002 | Each peripheral **shall** be able to raise an interrupt through the CLIC. | Event-driven real-time software. | Must | Sim | Interrupt test per peripheral passes. | D |
| REQ-VIS-001 | The SoC **shall** have a **camera input** that writes frames to the shared SRAM by **DMA**. | Lane and traffic-sign detection. | Must | Sim, FPGA | A test frame arrives in SRAM unchanged. | D |
| REQ-VIS-002 | The camera input **should** support **MIPI CSI-2** (board PHY on the FPGA) and check packet CRC/ECC, with a frame counter and timestamp. | Catch corrupted, frozen or late frames (SOTIF hooks). | Should | Sim | Corrupted and dropped frames are flagged. | RP |
| REQ-VIS-003 | The SoC **shall** have a small **INT8 MAC accelerator**. Number of MAC units: TBD (64 proposed, 6.4 GMAC/s at 100 MHz). | The scalar core alone is too slow for 1 to 2 GOPS of vision work. | Must | Sim | Known-answer tests on the accelerator pass. | D, RP |

### ⚠️ Important notes
- **QSPI** is needed for the external flash (see REQ-MEM-012), even though it was not in the first peripheral list.
- Peripheral and vision requirements are kept at block level here; each block spec will add detail.

## Testability and integration

| ID | Requirement | Why | Pri. | Check | Pass when | Src |
|---|---|---|---|---|---|---|
| REQ-TST-010 | The core **shall** pass the **RISC-V architectural compliance tests** for every implemented extension (I, M, A, C, Zfinx, Zicsr, Zifencei, PMP). | Proves ISA correctness. | Must | Comp | All selected compliance tests pass. | PD, RM |
| REQ-TST-011 | Functional **coverage** goals **shall** be defined in the verification plan and met before sign-off. Numbers: TBD. | Shows the tests are complete. | Must | Cov | Coverage report meets the plan. | PD |
| REQ-TST-012 | Each pipeline stage **shall** have SVA for its interface rules (for example the OBI port and AHB-Lite protocols). | Catch bugs at the source. | Should | SVA | Assertions exist and pass in regression. | MEM |
| REQ-TST-013 | A documented **instruction timing model** for WCET analysis **shall** be delivered, stating its assumptions (configuration, memory placement, bus wait states, interrupts, clock). | Main RV-RT success criterion. | Must | Insp, Sim | Timing model matches measured cycles in timing tests. | RM |
| REQ-TST-014 | The SoC **shall** run **bare-metal tests**, then **FreeRTOS**, on the FPGA. | FPGA deliverable. | Must | FPGA | Demo runs FreeRTOS with at least two tasks and an interrupt. | PD |
| REQ-TST-015 | The design **shall** go through the open-source **RTL-to-GDS** flow on an open PDK and produce a GDSII with clean **DRC** and **LVS** and a timing report. | Silicon-ready layout deliverable. | Must | Syn | GDSII exists; DRC/LVS clean; timing report attached. | PD |
| REQ-TST-016 | The RTL **shall** be synthesizable **SystemVerilog**, with no simulation-only constructs in design files. | Same RTL for FPGA and GDS. | Must | Syn | Both FPGA and ASIC synthesis run without errors. | RM |
| REQ-TST-017 | A timing **regression** (cycle counts of the timing benchmarks) **should** run with the functional regression. | Catch changes that break predictability. | Should | Sim | Regression flags any change in cycle counts. | RM |

### ⚠️ Important notes
- Each requirement needs a row in the traceability matrix once the verification plan folder has one.
- Open questions that block numbers in this document are tracked in `assumptions-risks.csv` and in each stage spec's open items.

## Revision history

| Version | Date | Author | Change |
|---|---|---|---|
| 0.1 | 2026-12-15 | Mohamed Emadeldin | Skeleton created |
| 0.2 | 2026-12-18 | Mohamed Emadeldin | Filled all sections from the 2026-12-11 spec decisions, the README, and the ID and MEM stage specs. PMP (8 regions) and A extension in v1; no branch prediction. Glossary added. Owner and Approver set to TBD. |
| 0.3 | 2026-12-21 | Mohamed Emadeldin | Matched to the resolved conflicts between the stage specs: branch penalty 2 or 3 cycles (REQ-CORE-003), misaligned peripheral access faults (REQ-MEM-001), request in EX and answer in MEM (REQ-MEM-003), ITCM and boot ROM port for data accesses (REQ-BUS-001). |
