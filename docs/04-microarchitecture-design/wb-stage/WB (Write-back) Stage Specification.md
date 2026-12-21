WB Stage Spec v1: Write-back, CSR and Traps

Title: WB (Write-back) Stage Specification
Document ID: DOC-11-WB
Version: 0.3
Status: Draft
Owner: Toqa Dawood (WB stage owner)
Reviewers: TBD
Approver: TBD
Applies to: RV-RT core, v1 (RV32IMAC + Zfinx + Zicsr + Zifencei, M + U modes, 5-stage in-order pipeline, automotive target)
Last updated: 2026-12-22
Related documents: CV32E40P User Manual v1.8.3, DOC-11-ID (ID stage spec), DOC-11-EX (EX stage spec), DOC-11-MEM (MEM stage spec), DOC-11-CTRL (pipeline controller spec), img/wb-stage-blocks.png

Master copy: this Markdown file. The PDF next to it is generated from it; edit this file, never the PDF. `wb_stage_spec_v0.docx` is the first draft (v0) and is out of date.

RV-RT core, 5-stage in-order, automotive target. Reference: CV32E40P User Manual v1.8.3 ("Manual" below).

## 1. General

### 1.1 Purpose

WB is the **commit point** of the pipeline. An instruction becomes architecturally visible here, or is cancelled here. The one exception is a CSR write, which happens in EX and is blocked there when an older instruction has a fault (section 2.1). WB does four jobs:

1. Writes one result per cycle into the register file (integer and Zfinx float share it).
2. Holds the CSR file (machine state). CSR instructions read and write it from EX.
3. Takes exceptions and interrupts precisely: all older instructions complete, no younger instruction has side effects.
4. Provides mcycle and minstret.

In CV32E40P, WB only writes load data back [Manual p.96]; the CSR file and controller sit beside the pipeline. Our trap unit and CSR file are new RTL, not a copy.

### 1.2 Block list (from the diagram)

| # | Block | Role |
| -- | -- | -- |
| 1 | Write-back mux | Selects the value written to rd |
| 2 | CSR file (Zicsr) | Machine state, PMP registers, CLIC registers. Accessed from EX |
| 3 | Trap unit | Finds the trap cause and target, updates the trap CSRs, handles mret |
| 4 | Perf counters | mcycle(h), minstret(h) |

Blocks outside WB that connect to it: register file, ID (forwarding), EX (CSR access), pipeline controller (flush and redirect), interrupt controller (CLIC), IF and MEM (PMP values and privilege mode).

The trap unit decides **what** happens (cause, `mepc`, target address). The [pipeline controller](../pipeline-controller/pipeline_controller.md) does the flush, the stall and the redirect.

### 1.3 v1 design choices [Decision]

| Topic | v1 choice | Later |
| -- | -- | -- |
| Write ports | 1 port, in-order commit | 2 ports, scoreboard |
| CSR location | CSR instructions read and write in **EX**; the CSR file sits next to WB | - |
| Interrupts | **CLIC**: vectored, priority levels, nesting | - |
| Exceptions | All in section 2.2, including PMP and access faults, misaligned atomics and ECALL from U | - |
| Privilege | **Machine (M) and User (U)** modes, PMP with 8 regions | None planned |
| Trap value | `mtval` implemented | - |
| Counters | mcycle, minstret | Event counters |
| WFI | Sleep and wake | - |
| Safety | None | Parity/ECC on CSRs |
| Debug | None | Debug module |

### 1.4 Interface signals (abstract view)

**Inputs from the MEM/WB pipeline register** (same list as MEM spec 3.4)

| Signal | Width | Meaning |
| -- | -- | -- |
| wb_valid | 1 | Slot holds a real instruction (not a bubble) |
| wb_pc | 32 | PC of this instruction (saved to mepc on an exception) |
| wb_rd | 5 | Destination register (`mem_rd_addr`) |
| wb_reg_write | 1 | Instruction writes a register |
| wb_sel | 2 | Result source: 00 = `wb_alu_result`, 01 = `wb_load_data` |
| wb_alu_result | 32 | Merged EX result: ALU, multiply/divide, FPU, CSR old value or link address |
| wb_load_data | 32 | Load/store unit result, already aligned and sign/zero extended |
| wb_exc_valid | 1 | Exception flagged earlier in the pipe |
| wb_exc_cause | 5 | Exception code |
| wb_exc_tval | 32 | Value for mtval |
| wb_exc_vec | 1 | The fetch fault happened on a CLIC vector-table read |
| wb_ecall / wb_ebreak / wb_mret / wb_wfi | 1 each | System instruction flags |
| wb_csr_status | 1 | Status CSR instruction, for the controller's `halt` |

**CSR access from EX** (EX spec 3.8)

| Signal | Dir | Width | Meaning |
| -- | -- | -- | -- |
| csr_addr | in | 12 | CSR address |
| csr_op | in | 2 | 01 write, 10 set, 11 clear |
| csr_wdata | in | 32 | rs1 value or zero-extended 5-bit immediate |
| csr_we, csr_re | in | 1 each | Really written / really read. `csr_we` is already blocked by `ex_kill` and `ex_flush` |
| csr_rdata | out | 32 | Old value, same cycle |
| fflags, fflags_we | in | 5, 1 | FPU flags NV, DZ, OF, UF, NX [Manual p.68], ORed into fcsr |

**Inputs from outside WB**

| Signal | Width | Source |
| -- | -- | -- |
| clic_irq_valid, clic_irq_id, clic_irq_level, clic_irq_shv | 1, 6, 8, 1 | CLIC: highest pending interrupt, its number, level, and whether it is vectored in hardware. 6 bits = 64 sources (proposed in REQ-IRQ-001) |
| irq_accept | 1 | Pipeline controller: the interrupt is accepted in this cycle. The trap unit stores its number, level and shv (2.3) |
| irq_commit, irq_mepc | 1, 32 | Pipeline controller: enter the stored interrupt now, with this return address |
| clk_i, rst_ni | 1 each | Top level. Reset is asserted asynchronously, released synchronously |
| mtvec_addr_i, hart_id_i | 32 each | Static configuration [Manual p.14] |

**Outputs**

| Signal | Width | To |
| -- | -- | -- |
| rf_waddr, rf_wdata, rf_we | 5, 32, 1 | Register file. ID also uses them as its WB forwarding source (`wb_rd`, `wb_data`, `wb_we` in ID spec 3.1) |
| wb_trap_valid | 1 | Pipeline controller: the instruction in WB takes an exception this cycle |
| wb_mret_valid, wb_wfi_valid | 1 each | Pipeline controller: MRET or WFI commits this cycle |
| trap_target_pc, trap_target_vec | 32, 1 | Pipeline controller: where to continue, valid from the cycle after the commit. `vec` = 1: it is a vector-table entry |
| irq_pending | 1 | Pipeline controller: an interrupt may be taken (rules in 2.3) |
| irq_wake | 1 | Pipeline controller: wake from WFI (2.5) |
| trap_taken, mret_done | 1 each | Load/store unit: clear the LR/SC reservation |
| irq_ack_o, irq_id_o | 1, 6 | CLIC, 1-cycle pulse with the number of the interrupt taken |
| priv_mode | 2 | IF, ID, MEM. 11 = M, 00 = U |
| pmpcfg, pmpaddr | 64, 256 | IF, MEM |
| mstatus_mprv, mstatus_mpp | 1, 2 | MEM |
| mstatus_tw, frm | 1, 3 | ID |
| mcounteren | 3 | ID: bits [2:0] = IR, TM, CY, for the check of U-mode counter reads |

### 1.5 MEM/WB pipeline register contents

All the "Inputs from the MEM/WB pipeline register" signals above, about 180 flops. [Decision]

- One bubble bit (wb_valid) marks an empty slot.
- The exception group (valid, cause, tval, vec) lets earlier stages pass a fault forward. Bus and memory errors are already in it, because the answer arrives in MEM.
- No parity or extra protection in v1.

### 1.6 Cycle timing (latency, stalls)

| Operation | Cost | Source |
| -- | -- | -- |
| WB mux to register file | 1 cycle, always | [Decision] |
| CSR instruction, ordinary | 1 cycle | EX spec 8.1 |
| CSR instruction on a status CSR | 4 cycles | ID spec 8.5, same as [Manual p.97] |
| CSR instruction that writes a PMP CSR | 4 cycles | Pipeline controller spec |
| Taken branch or jump | 3 cycles in total (4 for a 32-bit target that is not word-aligned) | REQ-CORE-003 |
| Load-use penalty | 1 cycle | REQ-CORE-004 |
| Divide / remainder | 33 cycles, fixed | EX spec 4.3 |
| fence.i | 3 cycles in total, done by the controller from EX | EX spec 8.1 |
| Exception or mret | 3 cycles from commit to the target instruction in ID | Pipeline controller spec |

**WB never stalls.** Divide and float instructions block in EX, and late memory answers are waited for in MEM, so every instruction that reaches WB is complete.

### 1.7 Hazards, flush and reset

**Hazards**

- One write port and in-order commit, so there are no write-write conflicts. CV32E40P needs two write ports with LSU priority over FPU [Manual p.96, p.109]; v1 avoids that. [Decision]
- WB is a forwarding source: its result goes to the forwarding muxes in **ID** (ID spec 7.4).

**Flush**

- An exception, mret or WFI in WB makes the controller flush every stage younger than WB.
- An interrupt is different: the controller flushes EX and younger, and lets MEM and WB finish (section 2.3).
- fence.i is handled by the controller when it leaves EX. It does nothing in WB.
- A faulting instruction writes no register.
- A younger load, store or CSR write must not take effect if an older instruction is faulting. The controller blocks it in EX with `ex_kill`. [Decision]

**Reset** [Manual p.69-77, p.111]

- Privilege mode = M
- mstatus = 0x0000_1800 (MPP = 11, MIE = 0: interrupts off)
- All PMP regions OFF, mintthresh = 0, no active interrupt level
- mcountinhibit = 0x0000_000D (counters off until software enables them)
- mtvec = mtvec_addr_i, CLIC mode
- The first PC (`boot_addr_i`, boot ROM) belongs to IF, and fetch enable belongs to the controller

### 1.8 Simple block diagram

![WB stage block diagram](img/wb-stage-blocks.png)

## 2. WB (Write-back) + CSR / traps

### 2.1 Where the CSR file sits (WB or EX)

**CV32E40P:** CSR instructions go through the EX path and the CSR file is a side block; many CSRs cost 4 cycles [Manual p.97].

**v1 decision: CSR instructions read and write in EX.** [Decision, 2026-12-21]

| Option | Pros | Cons |
| -- | -- | -- |
| **CSR in EX** | Result ready early: the next instruction uses it with no stall. Same as the ID and EX specs and CV32E40P | A CSR write must be blocked when an older instruction faults |
| CSR at WB | Writes happen only at commit | Result arrives late; younger readers of rd wait |

**How traps stay precise.** All exceptions of older instructions are known when they are in MEM at the latest, because the load/store unit gets its answer there. While an older instruction in MEM or WB has an exception, or is an ECALL, EBREAK, MRET or WFI, the controller raises `ex_kill` and the CSR write in EX does not happen.

**Rules**

- A CSR instruction reads the old value and writes the new value in one step in EX. The old value goes to rd through the normal result path.
- If it is a status CSR (ID spec 8.5), the controller holds younger instructions in ID until it has left WB, so they see the new state.
- If it writes a PMP CSR, the controller refetches the next instruction one cycle after the write.
- Unimplemented CSR, write to a read-only CSR, or an M-mode CSR in U mode: **ID** raises the illegal instruction exception. ID uses the CSR list below.
- Unsupported values written to WLRL/WARL fields are silently legalized, with no trap [Manual p.65].

**CSRs in v1**

| CSR | Notes |
| -- | -- |
| mstatus | MIE (bit 3), MPIE (bit 7), MPP (11 or 00), MPRV, TW. FS/SD read 0 with Zfinx. Reset 0x1800 |
| misa | Read-only. I, M, A, C and U set |
| mie / mip | Read 0 in CLIC mode; enable and pending bits are in the CLIC registers |
| mtvec | Base address and CLIC mode |
| mtvt | Base address of the CLIC vector table |
| mintstatus, mintthresh, mnxti | CLIC: active level, level threshold, next interrupt. Exact set depends on the CLIC version (open decision 1) |
| mscratch, mepc | Plain read/write |
| mcause | Interrupt bit and code, plus the CLIC fields for the previous level, MPP and MPIE |
| mtval | Written on every exception (section 2.2) |
| pmpcfg0, pmpcfg1, pmpaddr0 to pmpaddr7 | 8 PMP regions, used by IF and MEM |
| mcycle(h), minstret(h), mcountinhibit | 64-bit, inhibited at reset [Manual p.77-78] |
| mcounteren, cycle(h), instret(h) | User-mode read of the counters (Zicntr, REQ-ISA-007). ID makes a U-mode read illegal when its mcounteren bit is 0 (ID spec 9.1). `time` is open: it needs `mtime` from the timer block |
| mvendorid, marchid, mimpid, mhartid | Read-only IDs [Manual p.82] |
| fflags, frm, fcsr | Needed for Zfinx [Manual p.67-68] |

### 2.2 Trap priority order and precise exceptions

**Exceptions**

| Code | Name | Found in | mtval |
| -- | -- | -- | -- |
| 1 | Instruction access fault (PMP, no memory, ECC, flash error) | IF | Address that failed |
| 2 | Illegal instruction | ID | Instruction bits |
| 3 | Breakpoint (ebreak) | ID | 0 |
| 4 / 6 | Misaligned LR / misaligned SC or AMO | EX (load/store unit) | Address |
| 5 / 7 | Load / store or AMO access fault | EX (region rules, PMP) or MEM (bus error, timeout, 2-bit ECC) | Address of the part that failed |
| 8 / 11 | ECALL from U mode / from M mode | ID | 0 |

Misaligned loads and stores do not trap; they are split into two accesses (MEM spec). The exception is the peripheral range, where they give an access fault.

**Order for one instruction, highest first** [Decision, RISC-V privileged specification]

| Rank | Event | mepc value |
| -- | -- | -- |
| 1 | Instruction access fault | Faulting PC |
| 2 | Illegal instruction | Faulting PC |
| 3 | ebreak / ecall | The instruction's own PC |
| 4 | Misaligned atomic | Faulting PC |
| 5 | Load/store access fault | Faulting PC |

This order comes for free: each stage passes on an exception found earlier and does not look for more.

**An exception always wins over the system flags.** ID already clears `ecall`, `ebreak`, `mret` and `wfi` for an instruction with an exception (ID spec 9.2). The trap unit does not rely on it:

```
wb_trap_valid = wb_valid & (wb_exc_valid | wb_ecall | wb_ebreak);
wb_mret_valid = wb_valid & wb_mret & ~wb_exc_valid;
wb_wfi_valid  = wb_valid & wb_wfi  & ~wb_exc_valid;
cause         = wb_exc_valid ? wb_exc_cause : wb_ebreak ? 3 : (priv_mode == M) ? 11 : 8;
```

**Across instructions, the oldest wins.** This is automatic when traps are taken in order at WB. An interrupt waits until the instructions in MEM and WB have finished; if one of them has an exception, the exception is taken first.

**Precise exception rules** [Decision]

1. Detect faults early (IF, ID, EX, MEM) but only tag the instruction.
2. At WB, if wb_exc_valid, wb_ecall or wb_ebreak: suppress the register write, update mepc, mcause and mtval, set MPP to the old mode, MPIE <- MIE, MIE <- 0, privilege mode <- M, and raise `wb_trap_valid`.
3. The controller flushes the younger stages in the same cycle and redirects IF **one cycle later**, so that IF checks the first handler fetch with the new privilege mode.
4. mret: privilege mode <- MPP, MIE <- MPIE, the previous interrupt level is restored, then the same redirect one cycle later, to mepc.
5. An interrupt takes effect between instructions; the first instruction that did not finish re-executes after mret.
6. ecall and ebreak save their own PC; the handler adds 2 or 4 [Manual p.93].

### 2.3 CLIC interrupt entry and the latency target

**v1 uses the CLIC** (REQ-IRQ-001). CV32E40P has 19 lines, fixed priority and no hardware nesting [Manual p.85-87], so this part does not come from the manual but from the RISC-V CLIC specification.

**When an interrupt may be taken (`irq_pending`)**

- In M mode: MIE = 1 and level > max(mintthresh, active level).
- In U mode: any enabled interrupt with a level above 0, whatever MIE is.

**Entry sequence** [Decision]

1. The CLIC presents valid, id, level and shv. The trap unit raises `irq_pending`.
2. The controller accepts (`irq_accept` = 1): it throws away EX and younger, and lets MEM and WB finish. In the same cycle the trap unit **stores the id, level and shv**.
3. The controller raises `irq_commit` with `irq_mepc`, the PC of the oldest instruction it threw away.
4. Using the stored values, the trap unit writes mepc and mcause, updates mintstatus and the privilege mode, MPIE <- MIE, MIE <- 0, and pulses irq_ack_o for 1 cycle with irq_id_o.
5. One cycle later the controller redirects IF. If shv = 1, the target is the vector-table entry (mtvt + 4 x id) and IF reads the handler address itself; otherwise it is the mtvec base.

**If the interrupt changes between accept and commit** [Decision, 2026-12-22]

| What happens | Result |
| -- | -- |
| The interrupt line goes away | The stored interrupt is still taken and acknowledged. The handler finds no request in the device and returns |
| A higher-priority interrupt arrives | The stored one is entered first. The new one stays pending in the CLIC and can preempt it once the handler sets MIE |
| The instruction in MEM ends with an exception | The exception is taken. The stored values are dropped, no irq_ack_o is sent, and the interrupt is taken later if it is still pending |

So every accepted interrupt ends in exactly one of two ways, entry or an older exception, and mcause always matches the handler that runs.

**Nesting:** the handler saves mepc and mcause, then sets MIE. From then on a higher level can interrupt it.

**Latency target:** at most **100 cycles** worst case (REQ-IRQ-002, Must) and at most **20 cycles** typical (REQ-IRQ-003, Should), with handler and stack in tightly coupled memory. Our own goal is about 8 to 9 cycles when nothing is waiting on the bus. The cycle-by-cycle count is in the pipeline controller spec.

Worst-case contributors: a request sequence on the AHB bus (about 34 cycles, MEM spec 8.6). Divide, FDIV and FSQRT are aborted, so they add 1 cycle.

### 2.4 Performance counters

**From the manual**

- mcycle and minstret are always present and 64-bit [Manual p.61].
- All counters are inhibited out of reset (mcountinhibit = 0xD) [Manual p.62, p.77].
- Cost per extra event counter: 64 + 15 + 1 flops, an adder and enable logic [Manual p.63].
- Counters run on the gated clock, so they stop during sleep [Manual p.61].

**v1** [Decision]

- Implement mcycle(h), minstret(h) and mcountinhibit (no event counters).
- minstret counts at commit in WB, so flushed instructions are not counted.
- Later: 2 to 4 event counters (stalls, load-use, taken branches). EX already provides three event outputs.

### 2.5 WFI sleep and wake

**v1** [Decision] (REQ-PPA-007)

- wfi commits at WB, then sleep starts. A wake-up interrupt saves the PC of the instruction after wfi in mepc.
- The controller turns `fetch_enable_i` of IF off for every sleep and on again at wake-up. It is not a one-time start signal as in CV32E40P [Manual p.112].
- `irq_wake` = 1 when an enabled interrupt with a level high enough to preempt is pending. Global mstatus.MIE does not matter [Manual p.111].
- If `irq_wake` is already 1 when wfi commits, the core does not sleep.
- With MIE = 0, the core wakes and continues after the wfi without taking the interrupt.
- In U mode, wfi follows mstatus.TW (ID spec 4.4).
- The wake path (pending-interrupt logic) stays on an ungated clock.
- Counters stop while asleep. A running time base needs mtime on an ungated clock.

## 3. Roadmap

| Version | Adds |
| -- | -- |
| v1 | Single write port, CSR access from EX, M + U modes, PMP, all exceptions with mtval, CLIC, WFI sleep, mcycle/minstret |
| Later | Event counters, parity/ECC on CSRs and pipeline registers, debug module |

## 4. Verification target for v1

- riscv-arch-test for I, M, A, C, Zfinx, Zicsr, Zifencei and PMP.
- A directed test for each exception in section 2.2 from M and from U mode, and for mret to both modes.
- CLIC: vectoring, levels, threshold, preemption and nesting.
- An interrupt in every pipeline situation: load waiting on the bus, divide, split access, AMO, right after a taken branch.
- A CSR write directly after a load that gets a bus error must not change the CSR.
- MRET in U mode: only the illegal-instruction trap is taken; no return happens.
- An interrupt line that goes away, and a higher-priority one that arrives, between `irq_accept` and `irq_commit`.
- U-mode read of cycle and instret with each mcounteren bit at 0 and at 1.
- First handler fetch after a trap from U mode is checked as M mode; first fetch after mret to U mode is checked as U mode.
- Compare mepc, mcause and mtval against a reference simulator.

## 5. Open decisions

| # | Question | Status |
| -- | -- | -- |
| 1 | Which CLIC version, and how a vector-table fault (`wb_exc_vec`) is reported | Open |
| 2 | Number of interrupt sources and levels (64 and 16 proposed) | Open |
| 3 | `time` CSR: read mtime or trap | Open |
| 4 | Parity or ECC on CSRs and pipeline registers | Later |
| 5 | CSR in EX or WB; CLINT or CLIC; mtval; latency target; divider abort | Closed 2026-12-21: EX; CLIC; implemented; 100 / 20 cycles; abortable |
| 6 | CSRs that the RISC-V privileged specification requires but the list in 2.1 does not have: mstatush, mconfigptr, menvcfg(h), mhpmcounter3-31(h), mhpmevent3-31. They may all read 0. Until this is decided, ID treats them as illegal | Open. Proposed: add them as read-only 0 |
| 7 | Interrupt that changes between accept and commit | Closed 2026-12-22: stored at `irq_accept` (2.3) |
