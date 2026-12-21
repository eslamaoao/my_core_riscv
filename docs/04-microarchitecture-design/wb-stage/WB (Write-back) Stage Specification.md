WB Stage Spec v0: Write-back, CSR and Traps

Title: WB (Write-back) Stage Specification
Document ID: DOC-11-WB
Version: 0.1
Status: Draft
Owner: Toqa Dawood (WB stage owner)
Reviewers: TBD
Approver: TBD
Applies to: RV-RT core, baseline v0 (RV32IMAC + Zfinx, 5-stage in-order pipeline, automotive target)
Last updated: 2026-12-21
Related documents: CV32E40P User Manual v1.8.3, DOC-11-ID (ID stage spec), DOC-11-MEM (MEM stage spec), img/wb-stage-blocks.png

Master copy: this Markdown file. The PDF next to it is generated from it; edit this file, never the PDF.

RV32IMAC + Zfinx core, 5-stage in-order, automotive target. Reference: CV32E40P User Manual v1.8.3.

## 1. General

### 1.1 Purpose

WB is the **commit point** of the pipeline. An instruction becomes architecturally visible here, or is cancelled here. It does four jobs:

1. Writes one result per cycle into the register file (integer and Zfinx float share it).
2. Executes CSR instructions and holds machine state.
3. Takes exceptions and interrupts precisely: all older instructions complete, no younger instruction has side effects.
4. Provides mcycle and minstret.

In CV32E40P, WB only writes load data back [Manual p.96]; the CSR file and controller sit beside the pipeline. Merging them into one commit stage is new RTL, not a copy.

### 1.2 Block list (from the diagram)

| # | Block                       | Role                                 |
| -- | --------------------------- | ------------------------------------ |
| 1  | Write-back mux              | Selects the value written to rd      |
| 2  | CSR file (Zicsr)            | Machine state, CSR read/modify/write |
| 3  | Trap / exception controller | Trap entry, mret, flush, redirect    |
| 4  | Perf counters               | mcycle(h), minstret(h) in v0         |

Blocks outside WB that connect to it: register file, forwarding unit, PC generator, interrupt controller, fence.i / flush logic.

### 1.3 v0 design choices [Decision]

| Topic        | v0 choice                                                     | Later                           |
| ------------ | ------------------------------------------------------------- | ------------------------------- |
| Write ports  | 1 port, in-order commit                                       | 2 ports, scoreboard             |
| CSR location | CSR executes at WB                                            | CSR in EX for speed             |
| Interrupts   | CLINT-style, as in CV32E40P [Manual p.85-87]                | CLIC (v3)                       |
| Exceptions   | Illegal instruction, breakpoint, ECALL from M [Manual p.86] | PMP faults, misaligned AMO (v2) |
| Privilege    | Machine mode only [Manual p.6]                              | None planned                    |
| Counters     | mcycle, minstret                                              | Event counters (v1)             |
| WFI          | Treated as NOP                                                | Sleep and wake (v1)             |
| Safety       | None                                                          | Parity/ECC on CSRs (v3)         |
| Debug        | None                                                          | Debug module (v3)               |

### 1.4 Interface signals (abstract view)

**Inputs from the MEM/WB pipeline register**

| Signal                                 | Width  | Meaning                                         |
| -------------------------------------- | ------ | ----------------------------------------------- |
| wb_valid                              | 1      | Slot holds a real instruction (not a bubble)    |
| wb_pc                                 | 32     | PC of this instruction (saved to mepc)          |
| wb_is_c                              | 1      | Compressed instruction (PC+2 vs PC+4)           |
| wb_rd                                 | 5      | Destination register                            |
| wb_rd_we                             | 1      | Instruction writes a register                   |
| wb_sel                                | 3      | Result source: ALU/MulDiv, Load, CSR, FPU, Link |
| wb_alu_res                           | 32     | ALU or MulDiv result                            |
| wb_load_data                         | 32     | LSU result, already sign/zero extended          |
| wb_fpu_res                           | 32     | FPU result (Zfinx, goes to the integer file)    |
| wb_fpu_flags                         | 5      | NV, DZ, OF, UF, NX [Manual p.68]              |
| wb_link                               | 32     | Return address for jal/jalr                     |
| wb_csr_op                            | 2      | none / RW / RS / RC                             |
| wb_csr_imm                           | 1      | Immediate form of the CSR instruction           |
| wb_csr_addr                          | 12     | CSR address                                     |
| wb_csr_wdata                         | 32     | rs1 value or zero-extended 5-bit immediate      |
| wb_exc_valid                         | 1      | Exception flagged earlier in the pipe           |
| wb_exc_cause                         | 5      | Exception code                                  |
| wb_is_mret / ecall / ebreak / fencei | 1 each | System instruction flags                        |

**Inputs from outside WB**

| Signal                                     | Width   | Source                                                        |
| ------------------------------------------ | ------- | ------------------------------------------------------------- |
| irq_i                                     | 32      | Interrupt lines, level-sensitive, active high [Manual p.85] |
| clk_i, rst_ni                            | 1 each  | Top level [Manual p.14]                                     |
| fetch_enable_i                           | 1       | Top level [Manual p.14]                                     |
| boot_addr_i, mtvec_addr_i, hart_id_i | 32 each | Static configuration [Manual p.14]                          |

**Outputs**

| Signal                           | Width      | To                                                               |
| -------------------------------- | ---------- | ---------------------------------------------------------------- |
| rf_waddr                        | 5          | Register file                                                    |
| rf_wdata                        | 32         | Register file                                                    |
| rf_we                           | 1          | Register file                                                    |
| fwd_rd / fwd_data / fwd_valid | 5 / 32 / 1 | Forwarding unit                                                  |
| redirect_valid                  | 1          | PC generator                                                     |
| redirect_pc                     | 32         | PC generator (trap vector, mepc, or pc+4 for fence.i)            |
| flush                            | 1          | All stages younger than WB                                       |
| wb_stall_req                   | 1          | Hazard unit                                                      |
| irq_ack_o                      | 1          | Interrupt controller, 1-cycle pulse [Manual p.85]              |
| irq_id_o                       | 5          | Interrupt controller, valid when irq_ack_o = 1 [Manual p.85] |
| frm                              | 3          | FPU rounding mode                                                |
| fflags_set                      | 5          | Accrue flags into fflags                                         |

### 1.5 MEM/WB pipeline register contents

All the “Inputs from the MEM/WB pipeline register” signals above, about 190 flops. [Decision]

- One bubble bit (wb_valid) marks an empty slot.
- The exception group (valid, cause) lets earlier stages pass a fault forward.
- No parity or extra protection in v0.

### 1.6 Cycle timing (latency, stalls)

| Operation                                                                       | Latency                                                | Source          |
| ------------------------------------------------------------------------------- | ------------------------------------------------------ | --------------- |
| WB mux to register file                                                         | 1 cycle, always                                        | [Decision]    |
| CSR instruction (v0)                                                            | 1 cycle at WB                                          | [Decision]    |
| CSR instruction in CV32E40P: mstatus, mepc, mtvec, mcause, counters, debug CSRs | 4 cycles                                               | [Manual p.97] |
| CSR instruction in CV32E40P: all others                                         | 1 cycle                                                | [Manual p.97] |
| Taken branch / jump penalty in CV32E40P                                         | 3 / 2 cycles                                           | [Manual p.97] |
| Load-use penalty in CV32E40P                                                    | 1 cycle                                                | [Manual p.96] |
| Divide / remainder                                                              | 3 to 35 cycles                                         | [Manual p.97] |
| fence.i                                                                         | 2 cycles (3 if target is non-word-aligned)             | [Manual p.97] |
| Trap penalty                                                                    | About the pipeline depth; to be measured in simulation | [Decision]    |

WB never stalls on its own work. It requests a stall only when a long operation is still in flight (FPU or divider result not ready).

### 1.7 Hazards, flush and reset

**Hazards**

- One write port and in-order commit, so there are no write-write conflicts. CV32E40P needs two write ports with LSU priority over FPU [Manual p.96, p.109]; v0 avoids that. [Decision]
- WB is a forwarding source: its result goes back to the operand muxes in EX (fwd_*).
- Long-latency ops (divide, FPU): younger instructions that read the same rd wait. [Decision]

**Flush**

- Trap, mret and fence.i assert flush for every stage younger than WB.
- A faulting instruction writes no register.
- A store in MEM must not reach the bus if an older instruction in WB is faulting. [Decision]

**Reset** [Manual p.69-77, p.85, p.111]

- mstatus = 0x0000_1800 (MPP = 11)
- mie = 0 (all interrupts off)
- mcountinhibit = 0x0000_000D (counters off until software enables them)
- mtvec = {mtvec_addr_i[31:8], 6'b0, 2'b01} (vectored mode)
- PC = boot_addr_i; the clock stays gated until fetch_enable_i = 1

### 1.8 Simple block diagram

![WB stage block diagram](img/wb-stage-blocks.png)

## 2. WB (Write-back) + CSR / traps

### 2.1 Where the CSR file sits (WB or EX)

**CV32E40P:** CSR instructions go through the EX path and the CSR file is a side block; many CSRs cost 4 cycles [Manual p.97]. The manual does not state why.

**v0 decision: CSR instructions execute at WB.** [Decision]

| Option        | Pros                                                                                | Cons                                                                                            |
| ------------- | ----------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| CSR in EX     | Result ready early, short forwarding                                                | A CSR write could take effect before an older instruction faults, so exceptions are not precise |
| **CSR at WB** | Writes happen only at commit, so traps stay precise and mepc/mstatus are consistent | Result of csrr* arrives late; younger readers of rd wait                                       |

CSR instructions are rare, so the extra stall is cheap. Precision matters more for an automotive core.

**Rules**

- A CSR instruction waits in WB until all older instructions have committed.
- It reads the old value, writes the new value, and sends the old value to rd.
- If it changes mstatus.MIE, mie, mtvec or frm, flush younger instructions so they see the new state.
- Unimplemented CSR, or write to a read-only CSR: illegal instruction exception [Manual p.65].
- Unsupported values written to WLRL/WARL fields are silently legalized, with no trap [Manual p.65].

**CSRs in v0**

| CSR                                   | Notes                                                                                                |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| mstatus                               | MIE (bit 3), MPIE (bit 7), MPP fixed to 11. FS/SD read 0 with Zfinx. Reset 0x1800 [Manual p.69-70] |
| misa                                  | Read-only. I, M, C set; set A once atomics exist [Manual p.81]                                     |
| mie / mip                             | Bits 3 (MSI), 7 (MTI), 11 (MEI), 31:16 (fast). mip is read-only [Manual p.70, p.72-73]             |
| mtvec                                 | Direct (0) or vectored (1) mode, base 256-byte aligned [Manual p.71]                               |
| mscratch, mepc, mcause                | Plain read/write [Manual p.71-72]                                                                  |
| mtval                                 | Reads 0 in CV32E40P [Manual p.72]                                                                  |
| mcycle(h), minstret(h), mcountinhibit | 64-bit, inhibited at reset [Manual p.77-78]                                                        |
| mvendorid, marchid, mimpid, mhartid   | Read-only IDs [Manual p.82]                                                                        |
| fflags, frm, fcsr                     | Needed for Zfinx [Manual p.67-68]                                                                  |

### 2.2 Trap priority order and precise exceptions

**From the manual**

- Exceptions: illegal instruction (code 2), breakpoint (3), ECALL from M-mode (11) [Manual p.86].
- Interrupt priority, high to low: 31, 30, ... 16, 11, 3, 7 (timer lowest) [Manual p.86].
- Both mstatus.MIE and the matching mie bit must be 1 for an interrupt to be taken [Manual p.86].
- Entry: mepc <- PC, MPIE <- MIE, MIE <- 0, jump to mtvec [Manual p.85].
- Vectored mode: interrupts go to base + 4 x ID; exceptions always go to base [Manual p.85].
- mret: PC <- mepc, MIE <- MPIE [Manual p.85].
- No hardware nesting; software saves mepc/mstatus before re-enabling MIE [Manual p.87].
- Misaligned loads/stores do not trap; they split into two bus transactions [Manual p.103].

**Order at WB (v0)** [Decision]

| Rank | Event                             | mepc value                           |
| ---- | --------------------------------- | ------------------------------------ |
| 1    | Interrupt (by the priority above) | PC of the next instruction to commit |
| 2    | Illegal instruction               | Faulting PC                          |
| 3    | ebreak / ecall                    | The instruction’s own PC             |

Later versions add instruction access fault, misaligned AMO, and load/store access fault (PMP, bus error), ranked after illegal instruction and before ebreak/ecall as in the standard RISC-V convention.

Across instructions, the oldest wins. This is automatic when traps are taken in order at WB.

**Precise exception rules** [Decision]

1. Detect faults early (IF, ID, MEM) but only tag the instruction.
2. At WB, if wb_exc_valid: suppress the register write, update mepc and mcause, flush younger stages, redirect to the vector.
3. A store in MEM must not be issued until it is known to be older than any pending trap.
4. An interrupt takes effect between instructions; the interrupted instruction re-executes after mret.
5. ecall and ebreak save their own PC; the handler adds 2 or 4 [Manual p.93].

### 2.3 CLIC interrupt entry and the latency target

**v0 uses CLINT-style interrupts, not CLIC.** CV32E40P has 19 usable lines, fixed priority and no hardware nesting [Manual p.85-87]. CLIC is planned for v3 and is the biggest edit to the base: it changes mtvec, mie/mip and mcause, and adds per-interrupt levels, hardware preemption and optional hardware vectoring. Its CSRs (mtvt, mintstatus, mnxti, mintthresh) come from the RISC-V CLIC spec, not from this manual.

**CLIC entry sequence (v3 plan)** [Decision]

1. CLIC presents irq_valid, id, level, shv.
2. Take it if level > max(mintthresh, current level) and MIE = 1.
3. At the next instruction boundary: write mepc and mcause, update mintstatus, MPIE <- MIE, MIE <- 0.
4. Flush younger stages and pulse irq_ack_o for 1 cycle with irq_id_o.
5. If shv = 1, read the handler address from the vector table; otherwise jump to the mtvec base.

**Latency target** [Decision, not from the manual]

| Step                                        | Cycles        |
| ------------------------------------------- | ------------- |
| Interrupt input sync and arbitration        | 1-2           |
| Wait for current instruction to commit      | 0-1           |
| CSR update and flush                        | 1             |
| Vector table read (hardware vectoring only) | 1-2           |
| Fetch first handler instruction             | 1             |
| **Total, pin to first handler fetch**       | **about 6-8** |

Proposed requirement: **at most 8 cycles typical and 12 worst case**, with vectors and handlers in zero-wait-state TCM.

Worst-case contributors to bound: a divide in flight (up to 35 cycles; make it abortable or add 35) [Manual p.97]; FDIV/FSQRT (up to 19 cycles) [Manual p.97]; a misaligned access (2 bus transactions); bus wait states on the AHB path.

For v0, the interrupt latency is measured in simulation and recorded, with no requirement set.

### 2.4 Performance counters

**From the manual**

- mcycle and minstret are always present and 64-bit [Manual p.61].
- 0 to 29 optional event counters (NUM_MHPMCOUNTERS, default 1), 64-bit [Manual p.61].
- Each event selector has one bit per event, at most one bit set; 16 events [Manual p.61-62].
- All counters are inhibited out of reset (mcountinhibit = 0xD) [Manual p.62, p.77].
- Cost per extra event counter: 64 + 15 + 1 flops, an adder and enable logic [Manual p.63].
- time(h) is not implemented and traps [Manual p.63].
- Counters run on the gated clock, so they stop during sleep [Manual p.61].

**v0** [Decision]

- Implement mcycle(h), minstret(h) and mcountinhibit only (NUM_MHPMCOUNTERS = 0).
- minstret counts at commit in WB, so flushed instructions are not counted.
- v1 adds 2 to 4 event counters (stalls, load-use, taken branches).

### 2.5 WFI sleep and wake

**From the manual** [Manual p.111-113]

- wfi enters sleep when no wake condition is active; core_sleep_o = 1 and the core clock is gated off internally.
- Global mstatus.MIE does not affect wfi. A locally enabled interrupt (mie bit) becoming pending wakes the core.
- wfi is a plain NOP if debug_req_i is high or pending, the core is in debug mode, single-stepping, a trigger match is pending, or COREV_CLUSTER = 1.
- Wake-up: a locally enabled pending interrupt, or a debug request.
- If a wake condition coincides with wfi, the core never sleeps.
- On wake, core_sleep_o = 0 and execution resumes after the wfi.
- At startup the clock stays gated until fetch_enable_i = 1; afterward fetch_enable_i is ignored [Manual p.112].

**v0:** wfi is treated as a NOP. [Decision]

**v1 plan** [Decision]

- wfi commits at WB, then sleep starts, so a wake-up interrupt saves the PC of the instruction after wfi in mepc.
- The wake path (pending-interrupt logic) stays on an ungated clock.
- Wake-on-CAN comes from Toqa’s always-on domain; agree on that interface with her.
- Counters stop while asleep. A running time base would need an mtime in the always-on domain.

## 3. Roadmap

| Version | Adds                                                                         |
| ------- | ---------------------------------------------------------------------------- |
| v0      | Single write port, CSR at WB, CLINT-style traps, mcycle/minstret, wfi as NOP |
| v1      | Event counters, wfi sleep and wake                                           |
| v2      | PMP access faults, atomics (misaligned AMO trap), mtval filled in            |
| v3      | CLIC, parity/ECC on CSRs and pipeline registers, debug module                |

## 4. Verification target for v0

- riscv-arch-test for I, M, C and Zicsr.
- A directed test for each of the three exceptions, mret, and each interrupt line.
- Compare mepc and mcause against a reference simulator.

## 5. Open decisions

1. CSR execution point: WB (recommended) vs EX. Owner.
2. Single write port with in-order commit vs CV32E40P’s two ports.
3. CLINT now vs CLIC, which drives the CSR set and entry logic.
4. Interrupt-latency target (8 / 12 cycles) and whether the divider is abortable.
5. Whether mtval is implemented (needed once PMP faults exist).
6. Parity vs ECC on CSRs and pipeline registers.
