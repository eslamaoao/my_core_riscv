# Pipeline Controller: Block Design Specification

```
Title: Pipeline Controller Block Specification
Document ID: DOC-11-CTRL
Version: 0.2
Status: Draft
Owner: Mohamed Emadeldin (pipeline controller owner)
Reviewers: TBD
Approver: TBD
Applies to: RV-RT core, v1 (RV32IMAC + Zfinx + Zicsr + Zifencei, M+U modes, 5-stage in-order pipeline)
Last updated: 2026-12-22
Related documents: DOC-11-IF, DOC-11-ID, DOC-11-EX, DOC-11-MEM, DOC-11-WB (stage specs), DOC-02 (requirements)
```

## Words and short forms used in this document

| Short form | Stands for | What it means here |
|---|---|---|
| IF, ID, EX, MEM, WB | Instruction Fetch, Instruction Decode, Execute, Memory, Write Back | The 5 pipeline stages. |
| IF/ID, ID/EX, EX/MEM, MEM/WB | (pipeline registers) | The flip-flops between two stages. |
| RV-RT | RISC-V Real-Time | The name of our core. |
| Stall / hold | | An instruction stays in its stage for one more cycle. |
| Bubble | | An empty slot (`valid` = 0) that moves down the pipeline and does nothing. |
| Flush | | Throw away an instruction that must not run. |
| Kill | | Let an instruction move on but block all its effects. |
| Redirect | | Tell IF to continue at a new address. |
| Commit | | The moment an instruction finishes in WB. |
| Trap | | An exception or an interrupt. |
| LSU | Load/Store Unit | Does loads and stores. Request in EX, answer in MEM. |
| CSR | Control and Status Register | Special registers such as `mstatus` and `mepc`. |
| PMP | Physical Memory Protection | 8 address ranges with access rights, checked on every access. |
| CLIC | Core-Local Interrupt Controller | Our interrupt controller, with priority levels and vectored handlers. |
| IRQ | Interrupt Request | A signal that asks the core to run an interrupt handler. |
| M / U mode | Machine mode / User mode | The two privilege levels. |
| WFI | Wait For Interrupt | The instruction that puts the core to sleep. |
| MRET | Machine Return | The instruction that returns from a trap handler. |
| FSM | Finite State Machine | Logic that moves between a fixed set of states. |
| SVA | SystemVerilog Assertions | Checks in the RTL that fail the simulation when a rule is broken. |
| `mepc` | Machine Exception Program Counter | The CSR with the return address of a trap. |

## Scope

**What it covers:** the one block that decides, every cycle, which stage **moves**, which stage **waits**, which
instruction is **thrown away**, and where IF **continues**.

**What it does not cover:**

| Topic | Where it is |
|---|---|
| Finding load-use hazards, forwarding | ID spec, sections 7.4 and 8.1 |
| Branch decision and target | EX spec, section 5 |
| Memory request and answer | MEM spec |
| Trap cause, trap CSRs, interrupt priority | WB spec, section 2 |

---

## 1. Overview

### 1.1 What the controller does

> **In one line:** the stages report what they need, and the controller turns that into hold, bubble, flush and redirect
> signals.

| Job | Inputs | Result |
|---|---|---|
| **Stall** | Load-use, divide or float busy, memory waiting | Holds the right stages, puts a bubble behind them |
| **Halt** | A status CSR instruction in EX, MEM or WB | Holds the next instruction in ID until the CSR instruction has left WB |
| **Kill** | A fault, ECALL, EBREAK, MRET or WFI in MEM or WB | Blocks every effect of the instruction in EX |
| **Redirect** | Branch, jump, FENCE.I, PMP write, trap, MRET, interrupt, wake-up | One redirect to IF, from one place |
| **Interrupt entry** | `irq_pending` from the trap unit | Stops at a clean point and gives `mepc` |
| **Sleep** | WFI | Turns fetch off and on |

### 1.2 Block diagram

![Pipeline controller](img/pipeline_controller.svg)

### ⚠️ Important notes

> - **No other block flushes or redirects.** EX and WB only ask.
> - The controller has very little state: a 2-bit FSM and a 32-bit saved address with its `vec` bit.
> - It holds no instruction data.

---

## 2. Design decisions

| # | Topic | Choice | Why |
|---|---|---|---|
| C1 | Where the controller sits | A **separate block**, not inside ID | The ID spec already assumes it. Easier to verify alone. |
| C2 | Exceptions | Taken in **WB**, everything younger is flushed | The oldest instruction always wins, with no extra logic. |
| C3 | Interrupts | Flush **EX and younger**, let **MEM and WB finish** | The instruction in MEM may already have sent a memory request or written a CSR, so it must not run twice. |
| C4 | Redirect after a trap, MRET or PMP write | **One cycle after** the CSR update | IF checks PMP in the cycle of the redirect. One cycle later the new mode and rules are visible. |
| C5 | Branch, jump, FENCE.I | Redirect in the **same cycle** | Keeps the 2-cycle taken-branch penalty (REQ-CORE-003). |
| C6 | Stall while EX is busy | ID/EX **holds**, no bubble | A bubble would erase the divide in EX. |

---

## 3. Interfaces

Suggested module name: `rvrt_ctrl`. Port names add `_i` / `_o` to the names below.

### 3.1 Clock and reset

| Signal | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Core clock, not gated during sleep. |
| `rst_ni` | in | 1 | Active low. Asserted asynchronously, released synchronously. After reset: state RUN. |

### 3.2 Inputs

| Signal | Width | From | Meaning |
|---|---|---|---|
| `if_pc` | 32 | IF (`if_pc_o`) | Address of the next instruction IF will deliver |
| `if_idle` | 1 | IF | No fetch in flight |
| `id_valid`, `id_pc` | 1, 32 | IF/ID | Instruction in ID |
| `id_stall` | 1 | ID | Load-use hazard, or EX busy |
| `ex_valid`, `ex_pc` | 1, 32 | ID/EX | Instruction in EX |
| `ex_busy` | 1 | EX | Divide or float operation not finished |
| `ex_idle` | 1 | EX | No multi-cycle unit running |
| `ex_redirect_valid`, `ex_redirect_pc` | 1, 32 | EX (`redirect_valid`, `redirect_pc`) | Taken branch or jump |
| `ex_fence_i`, `ex_pmp_csr_wr`, `ex_next_pc` | 1, 1, 32 | EX | FENCE.I or PMP write leaves EX, and the address after it |
| `lsu_req_stall` | 1 | LSU | The request of the instruction in EX is not accepted yet |
| `lsu_resp_stall` | 1 | LSU | The instruction in MEM waits for its answer |
| `lsu_seq_busy` | 1 | LSU | A request sequence has started and must not be cut |
| `ex_csr_status`, `ex_mem_csr_status`, `wb_csr_status` | 1 each | ID/EX, EX/MEM, MEM/WB | A status CSR instruction is in that stage |
| `ex_mem_valid`, `mem_exc_valid`, `ex_mem_ecall`, `ex_mem_ebreak`, `ex_mem_mret`, `ex_mem_wfi` | 1 each | MEM | Used for `ex_kill`. `mem_exc_valid` includes a bus or ECC error that arrives in this cycle |
| `wb_valid`, `wb_pc`, `wb_exc_valid`, `wb_ecall`, `wb_ebreak`, `wb_mret`, `wb_wfi` | 1, 32, 1 each | MEM/WB | Used for `ex_kill` and for the address after WFI |
| `wb_trap_valid`, `wb_mret_valid`, `wb_wfi_valid` | 1 each | WB trap unit | Exception, MRET or WFI commits this cycle |
| `trap_target_pc`, `trap_target_vec` | 32, 1 | WB trap unit | Where to continue, valid one cycle after the commit |
| `irq_pending` | 1 | WB trap unit | An interrupt may be taken |
| `irq_wake` | 1 | WB trap unit | Wake from sleep |

### 3.3 Outputs

| Signal | Width | To | Meaning |
|---|---|---|---|
| `if_stall` | 1 | IF (`if_stall_i`) | Hold the PC and IF/ID |
| `redirect_valid`, `redirect_pc`, `redirect_vec` | 1, 32, 1 | IF | Continue at this address. `vec` = 1: it is a vector-table entry |
| `icache_inv` | 1 | IF | Clear the instruction cache (FENCE.I) |
| `fetch_enable` | 1 | IF | 0 while sleeping |
| `id_flush` | 1 | ID (`flush`) | Throw away the instruction in ID |
| `halt` | 1 | ID | Hold the instruction in ID, send bubbles |
| `ex_stall` | 1 | EX | The instruction cannot leave EX |
| `ex_flush` | 1 | EX, LSU | Throw away the instruction in EX. Divide and float operations abort |
| `ex_kill` | 1 | EX, LSU | Block every effect of the instruction in EX |
| `id_ex_hold`, `id_ex_bubble` | 1, 1 | ID/EX register | Keep, or load a bubble |
| `ex_mem_hold`, `ex_mem_bubble` | 1, 1 | EX/MEM register | Keep, or load a bubble |
| `mem_wb_bubble` | 1 | MEM/WB register | Load a bubble. This register never holds, because WB never stalls |
| `irq_accept` | 1 | WB trap unit | The interrupt is accepted in this cycle: store its number, level and `shv` |
| `irq_commit`, `irq_mepc` | 1, 32 | WB trap unit | Enter the stored interrupt now, with this return address |
| `core_sleep` | 1 | Clock gating | The core clock may stop |

---

## 4. Stall, halt and kill

### 4.1 Which stage waits

| Reason | IF/ID | ID/EX | EX/MEM | MEM/WB |
|---|---|---|---|---|
| Load-use (`id_stall`) | hold | **bubble** | moves | moves |
| Status CSR (`halt`) | hold | **bubble** | moves | moves |
| Divide or float (`ex_busy`) | hold | hold | **bubble** | moves |
| Request not accepted (`lsu_req_stall`) | hold | hold | **bubble** | moves |
| Answer late (`lsu_resp_stall`) | hold | hold | hold | **bubble** |

When there are several reasons, the one furthest down the table (closest to WB) decides.

### 4.2 Logic

```
halt     = (ex_valid & ex_csr_status) | (ex_mem_valid & ex_mem_csr_status) | (wb_valid & wb_csr_status);

hold_mem = lsu_resp_stall;
hold_ex  = lsu_resp_stall | lsu_req_stall | ex_busy;
hold_id  = hold_ex | id_stall | halt;

ex_stall = lsu_resp_stall | lsu_req_stall;          // ex_busy is EX's own signal

commit_flush  = wb_trap_valid | wb_mret_valid | wb_wfi_valid;
ex_flush      = commit_flush | irq_accept;           // irq_accept: section 6

if_stall      = hold_id;                             // a redirect wins inside IF
id_ex_hold    = hold_ex & ~id_flush;                 // flush beats hold
id_ex_bubble  = id_flush | (~hold_ex & (id_stall | halt));
ex_mem_hold   = hold_mem & ~commit_flush;
ex_mem_bubble = commit_flush | (~hold_mem & (hold_ex | ex_flush));
mem_wb_bubble = commit_flush | hold_mem;
```

### 4.3 Kill

```
mem_stops = ex_mem_valid & (mem_exc_valid | ex_mem_ecall | ex_mem_ebreak | ex_mem_mret | ex_mem_wfi);
wb_stops  = wb_valid     & (wb_exc_valid  | wb_ecall     | wb_ebreak     | wb_mret     | wb_wfi);
ex_kill   = mem_stops | wb_stops;
```

`ex_kill` blocks the CSR write, float flags, branch redirect, FENCE.I and PMP strobes, and the memory request of the
instruction in EX. One or two cycles later the older instruction commits and flushes it.

### ⚠️ Important notes

> - **Why MRET and WFI are in the list:** the instructions after them in memory are not the ones that should run next. For
>   example, the code after an `mret` may start with a CSR swap that must not happen.
> - **A late memory answer is safe:** while it is missing, `ex_stall` = 1, so the instruction in EX cannot leave or write a CSR.
> - **`ex_stall` and `ex_kill` do not come from flip-flops.** They depend on the memory answer (`data_rvalid`, `data_err`) of
>   the same cycle, and EX uses them for `redirect_valid` and for the memory request. This is a long path: memory answer →
>   `ex_stall` / `ex_kill` → `redirect_valid` → IF address. Check it in the first synthesis (open item 1).

---

## 5. Redirects

### 5.1 Sources and priority

| Priority | Source | When | Target | Also flushes |
|---|---|---|---|---|
| 1 | Exception, MRET (WB) | One cycle **after** the commit | `trap_target_pc` | ID, EX, MEM in the commit cycle; ID in the redirect cycle |
| 2 | Interrupt | One cycle **after** `irq_commit` | `trap_target_pc` | EX and ID when accepted (section 6) |
| 3 | Wake-up without an interrupt | One cycle after leaving SLEEP | saved address after WFI | Nothing left to flush |
| 4 | PMP CSR write (EX) | One cycle **after** the write | `ex_next_pc`, saved | ID in both cycles |
| 5 | FENCE.I (EX) | Same cycle, with `icache_inv` | `ex_next_pc` | ID |
| 6 | Taken branch, JAL, JALR (EX) | Same cycle | `ex_redirect_pc` | ID |

Two sources can never ask in the same cycle, except EX together with an older trap in WB. `ex_kill` already blocks EX in
that case.

### 5.2 Logic

```
redirect_valid = (state == REDIRECT) | ex_fence_i | ex_redirect_valid;
redirect_pc    = (state == REDIRECT) ? (use_saved_q ? saved_pc_q : trap_target_pc)
               : ex_fence_i          ? ex_next_pc
               :                       ex_redirect_pc;
redirect_vec   = (state == REDIRECT) & ~use_saved_q & trap_target_vec;
icache_inv     = ex_fence_i;

id_flush       = (state != RUN) | commit_flush | irq_accept
               | ex_redirect_valid | ex_fence_i | ex_pmp_csr_wr;
```

---

## 6. State machine

```mermaid
stateDiagram-v2
    [*] --> RUN
    RUN --> REDIRECT : exception or MRET commits
    RUN --> REDIRECT : PMP CSR write leaves EX
    RUN --> SLEEP : WFI commits
    RUN --> IRQ_DRAIN : irq_accept
    IRQ_DRAIN --> IRQ_DRAIN : MEM still has an instruction
    IRQ_DRAIN --> REDIRECT : MEM empty (irq_commit), or an exception commits
    SLEEP --> SLEEP : irq_wake = 0
    SLEEP --> IRQ_DRAIN : irq_accept
    SLEEP --> REDIRECT : irq_wake = 1, irq_pending = 0
    REDIRECT --> RUN : always, after 1 cycle
```

| State | What happens |
|---|---|
| **RUN** | Normal work. Sections 4 and 5. |
| **REDIRECT** | One cycle. IF gets the new address; the new privilege mode and PMP rules are active. |
| **IRQ_DRAIN** | EX and ID are empty. MEM and WB finish. |
| **SLEEP** | `fetch_enable` = 0. `core_sleep` = 1 once `if_idle` and `ex_idle` are 1. |

### 6.1 Accepting an interrupt

```
irq_accept = irq_pending & ( ((state == RUN) & ~lsu_seq_busy & ~ex_kill) | (state == SLEEP) );

// return address: the oldest instruction that is thrown away.
// Stored when accepting in RUN. In SLEEP the address after the WFI is already stored.
saved_pc   = ex_valid ? ex_pc : id_valid ? id_pc : if_pc;
```

| Step | Cycle | What happens |
|---|---|---|
| 1 | N | `irq_accept` = 1. EX and ID are flushed, a divide or float operation aborts, `saved_pc` is stored. The trap unit stores the interrupt number, level and `shv`. |
| 2 | N+1 | The instruction that was in MEM is in WB and finishes. MEM is empty, so `irq_commit` = 1 with `irq_mepc` = saved address. |
| 3 | N+2 | Redirect to the vector-table entry. |
| 4 | N+6 | First handler instruction in ID (4 cycles after the redirect, IF spec section 17). |
| 5 | N+7 | First handler instruction in EX. |

- If the instruction in MEM waits for the bus, step 2 waits too.
- **If that instruction gets an error,** its exception is taken first. The interrupt stays pending in the CLIC and is
  taken later.
- `irq_commit` = `(state == IRQ_DRAIN) & ~ex_mem_valid & ~wb_trap_valid`.
- **Once accepted, the interrupt is always entered,** even if its line goes away before `irq_commit`, unless an older
  instruction has an exception. The rules are in WB spec 2.3.

### 6.2 Sleep

1. WFI commits: younger instructions are flushed and the address after it (`wb_pc` + 4) is saved.
2. The state goes to SLEEP. If `irq_wake` is already 1, it leaves again in the next cycle.
3. On `irq_wake`: if `irq_pending` = 1, the controller raises `irq_accept` and goes to IRQ_DRAIN. The pipeline is empty, so
   `irq_commit` follows in the next cycle with the saved address. Otherwise it redirects to the saved address.

### ⚠️ Important notes

> - **Back-to-back loads do not block interrupts.** Only a request sequence that has started (`lsu_seq_busy`) does, not an
>   answer that is still pending.
> - The trap unit stores the CLIC number, level and `shv` in the cycle of `irq_accept` and uses the same values for `mcause`
>   and for the vector, so the two always match.

---

## 7. Cycle counts

| Event | Cost |
|---|---|
| Load-use | 1 bubble |
| Taken branch, jump, FENCE.I | 2 bubbles (3 for a 32-bit target that is not word-aligned) |
| Status CSR instruction | 4 cycles in total |
| PMP CSR write | 4 cycles in total |
| Exception or MRET, commit to target in ID | 3 cycles |
| Interrupt, accept to first handler instruction in EX | 7 cycles, when MEM is not waiting and the vector table is in the ITCM |

**Worst-case interrupt latency (estimate, not simulated):** about 2 cycles for synchronizing the input, plus 34 cycles for a
split access on a slow bus (MEM spec 8.6), plus 7 cycles for entry: **about 43 cycles**. This is inside the 100-cycle limit of
REQ-IRQ-002. It assumes the handler and the vector table are in the ITCM.

---

## 8. Corner cases

| # | Case | What the controller does |
|---|---|---|
| 8.1 | Exception in WB while a divide runs in EX | `ex_flush` aborts the divide; ID/EX gets a bubble (flush beats hold). |
| 8.2 | Taken branch in EX, exception in MEM | `ex_kill` blocks the branch redirect. The trap redirect follows. |
| 8.3 | Interrupt while a taken branch is in EX | `ex_flush` blocks the branch. `mepc` = the branch, which runs again after MRET. |
| 8.4 | Interrupt just after a taken branch, with EX and ID empty | `mepc` = `if_pc`, which is already the branch target. |
| 8.5 | Interrupt while a status CSR instruction is in MEM or WB | It has already written its CSR and finishes. `mepc` = the next instruction, in ID. |
| 8.6 | Interrupt in the middle of a split access or AMO | Waits for `lsu_seq_busy` = 0. |
| 8.7 | Load gets a bus error during IRQ_DRAIN | The exception is taken; the interrupt stays pending. |
| 8.8 | PMP write followed by a load | The load is flushed and fetched again, so both its fetch and its data access use the new rules. |
| 8.9 | Trap from U mode to M mode | The redirect comes one cycle after the mode change, so the handler is checked as M mode. |
| 8.10 | MRET to U mode | Same rule: the first user instruction is checked as U mode. |
| 8.11 | WFI with an interrupt already pending and MIE = 0 | Does not sleep; continues after the WFI. |
| 8.12 | Fetch fault on the vector-table read | IF delivers a faulting instruction; it is handled as a normal exception with `exc_vec` = 1. |
| 8.13 | The interrupt line goes away between `irq_accept` and `irq_commit` | The stored interrupt is entered anyway. |

---

## 9. Verification checklist

### 9.1 Directed tests

- [ ] Every row of the stall table (4.1), alone and in pairs.
- [ ] Load-use costs exactly 1 bubble; a divide followed by its use loses nothing.
- [ ] Every redirect source in 5.1, with the right target and cycle count.
- [ ] Interrupt in every FSM state and with each instruction type in EX, MEM and WB; compare `mepc` with a reference model.
- [ ] Interrupt during a long run of back-to-back loads: latency stays inside the limit.
- [ ] CSR write, branch, store and FENCE.I directly after a faulting load, an ECALL and an MRET: no effect.
- [ ] WFI: wake with and without taking the interrupt.

### 9.2 Assertions (SVA)

- [ ] No register is held and loaded with a bubble in the same cycle.
- [ ] After `ex_kill`, the instruction in EX never commits.
- [ ] `irq_accept` never happens with `lsu_seq_busy` = 1.
- [ ] Every `irq_accept` is followed by exactly one `irq_commit` or one `wb_trap_valid` before the next `irq_accept`.
- [ ] `redirect_valid` in REDIRECT is always one cycle after the CSR update.
- [ ] Every instruction commits, is flushed, or is run again: none is lost and none runs twice.
- [ ] REDIRECT lasts exactly 1 cycle.

---

## 10. Open items

| # | Item | Why it matters | Who / when |
|---|---|---|---|
| 1 | **Timing** of the memory answer (`data_rvalid`, `data_err`) → `ex_stall` / `ex_kill` → `data_req` and `redirect_valid` → IF address | May be the critical path. Fallbacks: leave `ex_kill` out of `redirect_valid` (IF then fetches a wrong address for a cycle or two and the trap redirect corrects it), or a registered redirect (+1 cycle per taken branch). | After first synthesis |
| 2 | **Clock gate cell**: who owns it? This block decides **when** to sleep (`fetch_enable`, `core_sleep`). Proposed: one gate for the whole core at the top level, driven by `core_sleep`; this block, the wake logic and the CLIC stay on the ungated clock. | `core_sleep` needs a user. | Team |
| 3 | **Interrupt that disappears** between `irq_accept` and `irq_commit` | Decided 2026-12-22: the trap unit stores the interrupt at `irq_accept`, a new output of this block (6.1, WB spec 2.3). | Closed |
| 4 | **Debug**: halt, resume and single step are not included | Needed for REQ-DBG-001. | After v1 |
| 5 | **Review by the stage owners** of the signal names in section 3 | All stages connect to this block. | IF, ID, EX, WB owners |

## Revision history

| Version | Date | Author | Change |
|---|---|---|---|
| 0.1 | 2026-12-21 | Mohamed Emadeldin | Initial version, written with the resolved conflicts between the five stage specs |
| 0.2 | 2026-12-22 | Islam Ashraf (ID owner), for review by the block owner | `irq_accept` output and the rule for an interrupt that goes away; wake-up from sleep uses the same entry sequence; timing of `ex_stall` / `ex_kill`; clock-gate proposal |
