# EX (Execute) Stage Specification

Dec 22, 2026 · EX stage owner · RV-RT core (RV32IMAC + Zfinx + Zicsr + Zifencei, M+U, 5-stage)

This Markdown file is the master copy. The PDF next to it is generated from it. Figures are in `img/`.

How to read the source tags in the tables: **(CV32E40P)** = taken from the CV32E40P User Manual v1.8.3 or its RTL; **(IF spec)**, **(ID spec)**, **(MEM spec)** = taken from the teammates' stage specs; **(REQ-...)** = `requirements.md`; **(CTRL spec)** = the [pipeline controller spec](../pipeline-controller/pipeline_controller.md); **(proposed)** = a choice made here that still needs team agreement (collected in section 13).

## Table of contents

1. [Scope and baseline](#1-scope-and-baseline)
2. [Overview](#2-overview)
3. [Interface: inputs and outputs](#3-interface-inputs-and-outputs)
4. [What each unit does](#4-what-each-unit-does)
5. [Branches, jumps and redirects](#5-branches-jumps-and-redirects)
6. [Results, forwarding and the EX/MEM register](#6-results-forwarding-and-the-exmem-register)
7. [Stall, flush and busy rules](#7-stall-flush-and-busy-rules)
8. [Cycle counts](#8-cycle-counts)
9. [Exceptions and precise state](#9-exceptions-and-precise-state)
10. [Timing paths and power](#10-timing-paths-and-power)
11. [Summary against CV32E40P](#11-summary-against-cv32e40p)
12. [Verification checklist](#12-verification-checklist)
13. [Open issues](#13-open-issues)
14. [References](#14-references)

---

## 1. Scope and baseline

The RV-RT core is a deterministic real-time MCU (REQ-CORE-005, 006, 007): fixed instruction timing, a documented worst case for every instruction, and no cycle count that depends on anything except the code and its data. EX is where most of that timing is decided, so every unit below has a fixed or bounded latency.

**EX does:**

1. Run the ALU for all RV32I arithmetic, logic, shift, compare, LUI, AUIPC and the address calculation of loads, stores and atomics.
2. Decide conditional branches and compute the target of branches, JAL and JALR. Send the redirect to IF.
3. Multiply and divide (M extension).
4. Run the Zfinx FPU (22 instructions) and report its flags.
5. Run CSR instructions (read the old value, send the operation to the CSR file).
6. Send the address, store data and memory controls to the load/store unit (LSU) in the same cycle, and build the EX/MEM register: result, register write controls, exception info.
7. Tell ID the result of the instruction in EX (`ex_result`) and whether EX is busy (`ex_busy`).
8. Raise the one-shot signals the controller needs for FENCE.I and for writes to PMP CSRs.

**EX does not:**

- Forward operands. ID forwards into ID (ID spec 7.4), so EX receives final operand values.
- Decode, or check illegal instructions or CSR legality (ID spec section 9).
- Check PMP for data, drive the memory port, or run atomics. The LSU does it, using the address EX computes in the same cycle (MEM spec).
- Redirect for traps, interrupts or MRET (trap unit and controller).
- Redirect for FENCE.I or a PMP CSR write: the controller does it (IF spec, `redirect_valid_i` row). EX only raises the strobes.
- Raise arithmetic exceptions. (The LSU can report a PMP, region or misaligned-atomic fault while the instruction is in EX; section 9.) RISC-V integer division never traps, and with the C extension branch targets are 16-bit aligned, so there is no instruction-address-misaligned trap.

### Baseline decisions that shape EX

| Item | Decision | Source |
| --- | --- | --- |
| Pipeline | 5 stages, in order, single issue | REQ-CORE-001, ID spec |
| Branch decision | EX, for all branches and jumps | REQ-CORE-003, ID spec |
| Taken branch or jump | 2 bubbles (3 cycles in total), 3 bubbles when the target is a 32-bit instruction that is not word-aligned; not-taken costs 0 extra | REQ-CORE-003, IF spec D2, D9 |
| Branch prediction | None | REQ-CORE-002, IF spec D9 |
| Forwarding | Into ID, sources EX, MEM, WB | ID spec 7.4 |
| CSR access stage | EX | ID spec 8.5 |
| FPU | Zfinx, single precision, integer register file | REQ-ISA-005 |
| Clock | 100 MHz baseline at the slowest corner, 200 MHz stretch | REQ-PPA-001, REQ-PPA-002 |
| Multi-cycle units | Must be interruptible | REQ-CORE-006 |

### Where EX differs from CV32E40P, and why

| Topic | CV32E40P | Our EX | Why |
| --- | --- | --- | --- |
| Pipeline | 4 stages (IF, ID, EX, WB) | 5 stages: MEM separate | REQ-CORE-001, MEM spec |
| Jumps (JAL, JALR) | Taken in ID, 2 cycles | Taken in EX, 3 cycles | REQ-CORE-003 puts all jumps in EX |
| MULH, MULHSU, MULHU | 5 cycles, 16-bit pieces | Same latency as MUL: 1 cycle (`MUL_LAT`, fallback 2) | Fixed timing, baseline sheet allows 1 or 2 cycles |
| Divide | 3 to 35 cycles, depends on operand b | Fixed 33 cycles (`DIV_EARLY_EXIT` = 0) | Same time for every operand |
| FPU | Outside the core (FPnew via the APU interface), non-blocking | Wrapped by EX, blocking | Determinism; see the note below |
| FENCE.I | Jump in ID, 2 cycles | Controller redirect, 3 cycles | IF spec |
| CSR access | 4 cycles for status CSRs, else 1 | Same | ID spec 8.5 |
| Operand forwarding | Into ID registers | Same | ID spec 7.4 |

> **Why the FPU blocks.** CV32E40P lets later non-FP instructions run while a multi-cycle FP operation works in the background. Its formal-verification report (User Manual Table 5.7) lists 8 bugs from exactly this: a late FPU write-back corrupted a misaligned load, a post-incremented load or store, MULH or JALR. A blocking FPU has no such case, needs no write-port arbiter, and every FP instruction has one fixed cost. The price is lost overlap. A non-blocking FPU can be a later version.

---

## 2. Overview

### 2.1 Where EX sits in the pipeline

![EX in the 5-stage pipeline](img/ex-stage-context.svg)

- **From ID** (through the ID/EX register): final operand values, controls, immediate, `pc` and `pc_link`.
- **To ID:** `ex_result` and `ex_busy`. ID uses them for forwarding and for stalling.
- **To IF:** `redirect_valid` and `redirect_pc` when a branch or jump is taken. IF fetches the target in the same cycle (IF spec D2).
- **To the controller:** `ex_fence_i`, `ex_pmp_csr_wr`, `ex_next_pc`, `ex_pc`, `ex_idle`.
- **To the LSU:** address, store data, memory controls (combinational, same cycle).
- **To MEM:** the EX/MEM register (result, register write controls, exception info).
- **From the controller:** `ex_stall`, `ex_flush`, `ex_kill`.
- **To and from the CSR file:** CSR operation, address, write data, `csr_rdata`, FPU flags.

### 2.2 Inside EX

![Blocks inside EX](img/ex-stage-blocks.svg)

| Block | What it does | Cycles in EX |
| --- | --- | --- |
| Operand select | Picks ALU inputs from rs1, PC, zero, rs2, imm (`alu_src_a`, `alu_src_b`) | 0 |
| ALU | 12 operations, section 4.1 | 1 |
| Branch / jump unit | Own comparator and own target adder, section 5 | 1 |
| Multiplier | One 33 x 33 signed multiplier for all four multiply instructions | 1 (`MUL_LAT` = 1) |
| Divider | Radix-2 serial, 32 iterations | 33, fixed |
| FPU wrapper | Zfinx FP32, blocking | 2 typical, at most 19 |
| CSR unit | Sends the operation, takes the old value | 1 |
| Result mux | Chooses the one result that goes to `ex_result` and the EX/MEM register | 0 |
| EX control | `ex_busy`, hold, flush, `ex_idle` | 0 |

Only one unit works at a time, because EX holds the instruction until it is done. That is why there is one result mux and no arbiter.

---

## 3. Interface: inputs and outputs

Names for the ID/EX inputs are exactly the ID spec 3.2 names. Names for the LSU and EX/MEM outputs are exactly the MEM spec 3.3 names. Suffixes `_i` and `_o` are left off, as in the ID spec.

### 3.1 Parameters

| Parameter | Default | Meaning | Source |
| --- | --- | --- | --- |
| `MUL_LAT` | 1 | Cycles for MUL, MULH, MULHSU, MULHU. 1 or 2. 2 is the fallback if the multiplier misses 100 MHz | proposed |
| `DIV_EARLY_EXIT` | 0 | 0 = fixed 33 cycles. 1 = 3 to 35 cycles depending on operand b (CV32E40P behaviour) | proposed |
| `FPU_EN` | 1 | Include the Zfinx FPU. Must stay 1 for REQ-ISA-005 | proposed |
| `FPU_ADDMUL_LAT` | 1 | Pipeline registers in the FP add, sub, mul, fma path | CV32E40P name, value proposed |
| `FPU_OTHERS_LAT` | 1 | Pipeline registers in the FP compare, convert, classify, sign-inject, min/max path | CV32E40P name, value proposed |

CV32E40P defaults both FPU latencies to 0 (purely combinational). That is too slow for 100 MHz in an open PDK, so we start at 1 and set the real values after the first synthesis.

### 3.2 Clock and reset

| Signal | Dir | Width | Description |
| --- | --- | --- | --- |
| `clk_i` | in | 1 | Core clock |
| `rst_ni` | in | 1 | Active-low reset, asserted asynchronously, released synchronously. Clears the divider and FPU state machines and `ex_busy` |

### 3.3 Inputs from the ID/EX register

All come from flip-flops, so they are stable for the whole cycle. Meaning and encodings are in the ID spec 3.2; this table says what EX does with each one.

| Signal | Width | Used by EX for |
| --- | --- | --- |
| `valid` | 1 | 0 = bubble. A bubble causes no side effect anywhere in EX |
| `pc` | 32 | AUIPC, branch target base, `ex_mem_pc` |
| `pc_link` | 32 | Value JAL and JALR write to rd; `ex_next_pc` for FENCE.I and PMP writes |
| `rs1_data`, `rs2_data`, `rs3_data` | 32 each | Operands, already forwarded in ID. `rs3_data` only for FMA |
| `imm` | 32 | Immediate (also the CSR 5-bit uimm, zero-extended) |
| `rd` | 5 | Passed to `ex_mem_rd_addr` |
| `alu_op` | 4 | ALU operation, 12 values (section 4.1) |
| `alu_src_a` | 2 | ALU input A: rs1, PC or zero |
| `alu_src_b` | 1 | ALU input B: rs2 or imm |
| `branch`, `jal`, `jalr` | 1 each | Control transfer type |
| `funct3` | 3 | Branch condition; memory size and sign |
| `md_en`, `md_op` | 1, 3 | M extension on, and which one (equals funct3) |
| `fp_en`, `fp_op`, `fp_rm` | 1, 5, 3 | Zfinx on, which operation, final rounding mode (ID already resolved `frm`) |
| `mem_read`, `mem_write` | 1 each | Load, store |
| `amo_en`, `amo_op` | 1, 5 | LR, SC or AMO, and funct5 |
| `amo_aq`, `amo_rl` | 1 each | Ordering bits. EX ignores them (single hart, in-order) |
| `csr_en`, `csr_op`, `csr_imm`, `csr_addr`, `csr_we`, `csr_re` | 1, 2, 1, 12, 1, 1 | CSR instruction (section 4.6) |
| `csr_status` | 1 | Status CSR. Passed on to the controller path unchanged |
| `reg_write` | 1 | Write rd at WB (already 0 for x0) |
| `wb_sel` | 2 | ID's choice: ALU, memory, PC link or CSR. EX converts it (section 6.3) |
| `fence`, `fence_i`, `ecall`, `ebreak`, `mret`, `wfi` | 1 each | System instructions. `fence_i` is used by EX, the rest are passed on |
| `exc_valid`, `exc_cause`, `exc_tval`, `exc_vec` | 1, 5, 32, 1 | Exception already found in IF or ID. Passed on |

### 3.4 Inputs from the controller and the CSR file

| Signal | Width | From | Meaning |
| --- | --- | --- | --- |
| `ex_stall` | 1 | Controller | The instruction cannot leave EX: its memory request is not accepted yet, or MEM is waiting for an answer. EX holds everything this cycle |
| `ex_flush` | 1 | Controller | Kill the instruction in EX: a trap or interrupt is being taken. No side effect, units abort |
| `ex_kill` | 1 | Controller | An older instruction in MEM or WB has an exception, or is an ECALL, EBREAK, MRET or WFI: suppress every side effect of the instruction in EX (CSR write, FP flags, redirect, strobes, memory request) (ID spec 8.5, last paragraph) |
| `csr_rdata` | 32 | CSR file | Old value of the CSR addressed by `csr_addr` |

### 3.5 Outputs to the EX/MEM register

| Signal | Width | Meaning |
| --- | --- | --- |
| `ex_mem_valid` | 1 | A real instruction moves to MEM. 0 = bubble |
| `ex_mem_pc` | 32 | Instruction address, passed on for traps |
| `ex_mem_alu_result` | 32 | The result for rd (ALU, M, FP, CSR old value or link). For loads, stores and atomics it holds the address, for debug only |
| `ex_mem_rd_addr` | 5 | = `rd` |
| `ex_mem_reg_write` | 1 | = `reg_write`, forced to 0 if the instruction is dropped or has an exception |
| `ex_mem_wb_sel` | 2 | 00 = `alu_result`, 01 = LSU data (MEM spec 3.3) |
| `ex_mem_exc_valid`, `ex_mem_exc_cause`, `ex_mem_exc_tval`, `ex_mem_exc_vec` | 1, 5, 32, 1 | Exception from IF or ID, passed on. If there is none, the LSU rule-check fault of this cycle (`lsu_ex_exc_*`, section 3.10) |
| `ex_mem_fence` | 1 | FENCE. No action needed in MEM: accesses are already in order |
| `ex_mem_ecall`, `ex_mem_ebreak`, `ex_mem_mret`, `ex_mem_wfi` | 1 each | For the trap unit |
| `ex_mem_csr_status` | 1 | For the controller halt (ID spec 8.5) |

MEM does not use the last three rows. They travel through EX/MEM and MEM/WB to reach the trap unit and the controller (MEM spec 3.3 and 3.4).

### 3.6 Outputs to ID

| Signal | Width | Meaning |
| --- | --- | --- |
| `ex_result` | 32 | Result of the instruction in EX **this cycle**: ALU, multiply, divide, FPU, CSR old value or `pc_link`. Valid when `ex_busy` = 0. Not valid for loads (their data comes later) |
| `ex_busy` | 1 | The instruction in EX is a multi-cycle one and is not finished (section 7.1) |

`ex_valid`, `ex_is_load`, `ex_rd` and `ex_reg_write` that the ID spec also uses are **contents of the ID/EX register** (`valid`, `mem_read | amo_en`, `rd`, `reg_write`), so EX does not drive them. `ex_is_load` is `mem_read | amo_en`.

### 3.7 Outputs to IF and the controller

| Signal | Width | To | Meaning |
| --- | --- | --- | --- |
| `redirect_valid` | 1 | IF, through the controller (`redirect_valid_i`) | Taken branch, JAL or JALR. Combinational, one cycle |
| `redirect_pc` | 32 | IF, through the controller (`redirect_pc_i`) | Target. Bit 0 is 0 |
| `ex_fence_i` | 1 | Controller | FENCE.I is leaving EX: raise `redirect_valid_i` to `ex_next_pc` and `icache_inv_i` (IF spec, fence.i) |
| `ex_pmp_csr_wr` | 1 | Controller | A PMP CSR write (`pmpcfg0`, `pmpcfg1`, `pmpaddr0` to `pmpaddr7`) is leaving EX: redirect to `ex_next_pc` in the **next** cycle, when the new PMP rules are active (IF spec, section 7) |
| `ex_next_pc` | 32 | Controller | = `pc_link` of the instruction in EX |
| `ex_pc` | 32 | Controller | = `pc` of the instruction in EX. Becomes `mepc` when an interrupt stops this instruction |
| `ex_idle` | 1 | Controller | No multi-cycle unit is running (WFI waits for it) |
| `ex_busy` | 1 | Controller | Same as section 3.6 |

`redirect_valid`, `ex_fence_i` and `ex_pmp_csr_wr` are one-shot strobes: they are high only in the cycle the instruction actually leaves EX (section 5.3).

### 3.8 Outputs to the CSR file

| Signal | Width | Meaning |
| --- | --- | --- |
| `csr_addr_o` | 12 | = `csr_addr` |
| `csr_op_o` | 2 | = `csr_op`: write, set, clear |
| `csr_wdata_o` | 32 | `csr_imm ? imm : rs1_data` |
| `csr_we_o` | 1 | `csr_en & csr_we & valid & ~ex_kill & ~ex_flush & ~ex_stall & ~exc_valid` |
| `csr_re_o` | 1 | `csr_en & csr_re & valid` |
| `fflags_o` | 5 | NV, DZ, OF, UF, NX of the FP operation |
| `fflags_we_o` | 1 | FP operation finishes now, not killed (same gating as `csr_we_o`). The CSR file ORs `fflags` into `fcsr` |

### 3.9 Event outputs for the performance counters (optional)

| Signal | Width | Meaning |
| --- | --- | --- |
| `evt_branch` | 1 | Conditional branch left EX |
| `evt_branch_taken` | 1 | It was taken |
| `evt_ex_stall` | 1 | `ex_busy` or `ex_stall` this cycle |

### 3.10 To and from the load/store unit (LSU)

Combinational, in the cycle the instruction is in EX (MEM spec 3.3).

| Signal | Dir | Width | Meaning |
| --- | --- | --- | --- |
| `ex_lsu_valid` | out | 1 | `valid & ~exc_valid` |
| `ex_lsu_addr` | out | 32 | `rs1 + imm`, straight from the ALU adder |
| `ex_lsu_wdata` | out | 32 | `rs2_data`, passed through (store data, AMO or SC operand) |
| `ex_lsu_read` | out | 1 | Load, LR or AMO (section 6.4) |
| `ex_lsu_write` | out | 1 | Store, SC or AMO (section 6.4) |
| `ex_lsu_size` | out | 2 | `funct3[1:0]`: 00 byte, 01 half, 10 word. AMO, LR, SC: 10 |
| `ex_lsu_unsigned` | out | 1 | `funct3[2]` for loads |
| `ex_lsu_atomic` | out | 1 | = `amo_en` |
| `ex_lsu_amo_op` | out | 5 | = `amo_op` |
| `lsu_ex_exc_valid`, `lsu_ex_exc_cause`, `lsu_ex_exc_tval` | in | 1, 5, 32 | PMP, region or misaligned-atomic fault. EX puts it into the EX/MEM exception fields |

---

## 4. What each unit does

### 4.1 ALU

`alu_src_a` and `alu_src_b` choose the inputs. The encodings here are the same as in ID spec 3.4:

| `alu_src_a` | Input A |
| --- | --- |
| 00 | `rs1_data` |
| 01 | `pc` |
| 10 | 0 |

| `alu_src_b` | Input B |
| --- | --- |
| 0 | `rs2_data` |
| 1 | `imm` |

| `alu_op` | Operation | Result | Used by |
| --- | --- | --- | --- |
| 0000 | ADD | A + B | ADD, ADDI, load/store/AMO address, AUIPC |
| 0001 | SUB | A - B | SUB |
| 0010 | SLL | A << B[4:0] | SLL, SLLI |
| 0011 | SLT | signed A < B ? 1 : 0 | SLT, SLTI |
| 0100 | SLTU | unsigned A < B ? 1 : 0 | SLTU, SLTIU |
| 0101 | XOR | A ^ B | XOR, XORI |
| 0110 | SRL | A >> B[4:0] logical | SRL, SRLI |
| 0111 | SRA | A >> B[4:0] arithmetic | SRA, SRAI |
| 1000 | OR | A \| B | OR, ORI |
| 1001 | AND | A & B | AND, ANDI |
| 1010 | PASS_A | A | CSR register forms (result not used, see 4.6) |
| 1011 | PASS_B | B | LUI; CSR immediate forms (result not used, see 4.6) |

- One cycle, no stall. The result is forwardable to the next instruction (0 bubbles) because ID takes `ex_result` in the same cycle.
- Address calculation for loads, stores and atomics uses the same adder: `rs1 + imm`. For LR, SC and AMO the ID sends `imm` = 0 (ID spec 10). There is no separate address unit.
- The comparator for branches is **not** the ALU subtractor (section 5.1).

### 4.2 Multiplier

| `md_op` (= funct3) | Instruction | Operand a | Operand b | Result |
| --- | --- | --- | --- | --- |
| 000 | MUL | signed | signed | product[31:0] |
| 001 | MULH | signed | signed | product[63:32] |
| 010 | MULHSU | signed | unsigned | product[63:32] |
| 011 | MULHU | unsigned | unsigned | product[63:32] |

One 33 x 33 signed multiplier (operands sign- or zero-extended by one bit) makes the full 64-bit product, so **all four instructions take the same time**. With `MUL_LAT` = 1 the result is on `ex_result` in the same cycle. With `MUL_LAT` = 2 there is a register inside the array: `ex_busy` is 1 in the first cycle and 0 in the second.

> **Decision.** CV32E40P builds a smaller 32 x 32 multiplier (1 cycle for `mul`) and computes the high half in 5 cycles from 16-bit pieces. We use one full multiplier instead, because REQ-CORE-005 wants a documented time per instruction, and the baseline working sheet only allows a "single-cycle or 2-cycle" multiplier. The cost is a larger array. If it misses 100 MHz in the slowest corner, `MUL_LAT` = 2 is the fallback; if area is the problem, the CV32E40P scheme (MUL 1 cycle, others 5) is the second fallback. Open issue 4.

### 4.3 Divider

| `md_op` | Instruction | Result |
| --- | --- | --- |
| 100 | DIV | signed quotient |
| 101 | DIVU | unsigned quotient |
| 110 | REM | signed remainder |
| 111 | REMU | unsigned remainder |

- Radix-2 serial divider: 1 cycle to load, 32 iterations, so **33 cycles in EX, for every operand**. `ex_busy` is 1 in the first 32 cycles and 0 in the 33rd, when the result is on `ex_result`.
- Special cases follow the RISC-V M extension and take the same 33 cycles (so timing never depends on the data):

| Case | Quotient | Remainder |
| --- | --- | --- |
| Divide by zero | all ones (`0xFFFFFFFF`) | the dividend |
| Overflow: `-2^31 / -1` (signed) | `-2^31` | 0 |

- No trap is ever raised.
- **Interruptible (REQ-CORE-006).** The divider changes nothing outside itself until the last cycle. `ex_flush` aborts it at any cycle. The interrupted DIV is re-run after MRET, because `mepc` points to it.
- With `DIV_EARLY_EXIT` = 1 the iteration count follows the leading zeros of operand b: 3 to 35 cycles (CV32E40P Table 12.1). Not the default: the worst case would then be 35, and cycle counts would depend on data.

### 4.4 FPU wrapper (Zfinx)

- Single precision only (`FLEN` = `XLEN` = 32). Operands are integer registers, so there is no NaN-boxing, no FP register file, no `FLW`/`FSW`/`FMV` and no `mstatus.FS`.
- Core: the same FPnew unit CV32E40P uses (`cv32e40p_fp_wrapper.sv`), configured for FP32 only. Inputs: `rs1_data`, `rs2_data`, `rs3_data` (FMA only), `fp_op`, `fp_rm`. Output: 32-bit result (an FP value, or an integer for compare, classify and convert-to-int) and 5 flags. The `fp_op` encoding is in ID spec 3.4. ID has already rejected illegal rounding modes (ID spec section 9).
- **Blocking:** the instruction stays in EX until the result is ready. `ex_busy` is 1 until the last cycle (section 7.1).

| Group | `fp_op` (22 instructions, ID spec 4.7) | Cycles in EX |
| --- | --- | --- |
| Add and multiply (7) | FADD.S, FSUB.S, FMUL.S, FMADD.S, FMSUB.S, FNMSUB.S, FNMADD.S | `1 + FPU_ADDMUL_LAT` = 2 |
| Other (13) | FSGNJ.S, FSGNJN.S, FSGNJX.S, FMIN.S, FMAX.S, FEQ.S, FLT.S, FLE.S, FCLASS.S, FCVT.W.S, FCVT.WU.S, FCVT.S.W, FCVT.S.WU | `1 + FPU_OTHERS_LAT` = 2 |
| Divide and square root (2) | FDIV.S, FSQRT.S | at most 19 (CV32E40P Table 12.1) |

- With a combinational FPU (latency 0) these would be 1 cycle, but at 100 MHz that is unlikely to close.
- The FDIV and FSQRT worst case of 19 is the CV32E40P figure for FPnew. The exact fixed value for our configuration must be written into REQ-CORE-005 after integration (open issue 5).
- Flags: `fflags_o` and `fflags_we_o` go to the CSR file in the last cycle, unless killed (section 9).
- The FPU is kept idle (inputs held at 0, clock enable off) whenever `fp_en` is 0 and no operation is running. See section 10.

### 4.5 Branch and jump unit

See section 5.

### 4.6 CSR unit

| Field | Value |
| --- | --- |
| Operation | `csr_op`: 01 write (CSRRW), 10 set (CSRRS), 11 clear (CSRRC) |
| Write data | `csr_wdata_o` = `csr_imm ? imm : rs1_data` (the `imm` input holds the 5-bit uimm, zero-extended) |
| Read | `csr_rdata` (old value) goes to `ex_result` when `csr_en` = 1 |
| Write | The CSR file computes the new value from the old value, `csr_op` and `csr_wdata_o` |
| Cycles in EX | 1 |

- `csr_we` and `csr_re` come from ID and already follow the Zicsr rules (for example CSRRS with rs1 = x0 does not write, CSRRW with rd = x0 does not read).
- Legality (CSR exists, read-only, privilege) is checked in ID, so EX never sees an illegal CSR instruction.
- A CSR instruction is not a branch, but a **status CSR** (`csr_status` = 1: mstatus, mepc, mtvec, mcause, frm, fcsr writes, counters) makes the controller halt IF and ID for 3 cycles, so the CSR instruction costs 4 cycles (ID spec 8.5, same as CV32E40P). EX only passes `csr_status` on.
- A write to a **PMP CSR** (`pmpcfg0`, `pmpcfg1`, `pmpaddr0` to `pmpaddr7`) is not in ID's status list but must be followed by a redirect to the next instruction (IF spec, PMP section). EX raises `ex_pmp_csr_wr` for the controller. The redirect comes one cycle after the write, so the new rules are already active when the next instruction is fetched. Cost: 4 cycles in total.
- `csr_we_o` and `fflags_we_o` are suppressed when `ex_kill` is 1 (section 9).

---

## 5. Branches, jumps and redirects

### 5.1 How the decision is made

| Step | Rule |
| --- | --- |
| Comparator | Compares `rs1_data` and `rs2_data` directly from the ID/EX register: `eq`, `lt` (signed), `ltu` (unsigned). Separate from the ALU, so the decision does not wait for the ALU input mux and adder |
| Condition | `funct3`: 000 BEQ, 001 BNE, 100 BLT, 101 BGE, 110 BLTU, 111 BGEU |
| Target adder | `(jalr ? rs1_data : pc) + imm`. For JALR bit 0 is cleared. One dedicated adder, independent of the ALU |
| Taken | `branch & condition`, or `jal`, or `jalr` |
| Link | `pc_link` goes to rd through the result mux for JAL and JALR |

> **Why a dedicated target adder.** The redirect path is the IF critical path (IF spec D2: EX target, address mux, PMP, ITCM address pins in one cycle), and an ALU path with its operand mux would be slower than a plain adder.

### 5.2 Penalty

![Taken branch](img/01_taken_branch.svg)

| Case | Cycles seen by the program | Source |
| --- | --- | --- |
| Branch not taken | 1 (no penalty) | REQ-CORE-003, CV32E40P |
| Branch taken, target word-aligned or 16-bit instruction | 3 (2 bubbles) | REQ-CORE-003, IF spec D2 |
| JAL, JALR | 3 (2 bubbles) | REQ-CORE-003. CV32E40P takes jumps in ID (2 cycles) |
| Taken, target is a 32-bit instruction at an address ending in `10` | 4 | IF spec, aligner case F |

The last row is an extra cycle that IF documents (case F: the aligner waits for the second word) and REQ-CORE-003 now lists. The case is known at compile time, so timing stays predictable. Software avoids it by aligning branch targets to 4 bytes.

No branch prediction: IF fetches sequentially, and the two wrong-path instructions are dropped by the controller flush.

### 5.3 One-shot rule

An instruction can stay in EX for several cycles (`ex_busy`, `ex_stall`). A redirect must happen once, in the cycle the instruction leaves EX, or IF would be flushed again and again:

```
leaves_ex      = valid & ~ex_flush & ~ex_kill & ~ex_stall & ~exc_valid   (single-cycle instructions)
redirect_valid = leaves_ex & ( jal | jalr | (branch & condition) )
ex_fence_i     = leaves_ex & fence_i
ex_pmp_csr_wr  = leaves_ex & csr_en & csr_we & csr_addr is a PMP CSR
```

`ex_stall` and `ex_kill` are **not** registered: the controller builds them from the memory answer of the same cycle (`data_rvalid`, `data_err`; CTRL spec 4.3). So the redirect also waits for the memory answer (path P7 in 10.1). The fallbacks are listed there.

### 5.4 What EX does not redirect

Traps, interrupts, MRET, FENCE.I and PMP CSR writes are redirected by the controller. EX only gives them `ex_fence_i`, `ex_pmp_csr_wr` and `ex_next_pc`.

---

## 6. Results, forwarding and the EX/MEM register

### 6.1 Result mux

| Priority | Condition | Result |
| --- | --- | --- |
| 1 | `md_en` | Multiplier or divider result |
| 2 | `fp_en` | FPU result |
| 3 | `csr_en` | `csr_rdata` |
| 4 | `jal` or `jalr` | `pc_link` |
| 5 | otherwise | ALU result |

The decoder sets at most one of these (ID spec 10), so the priority only matters for a bubble, where `valid` = 0 anyway.

### 6.2 What ID forwards and when

![Forwarding and load-use](img/02_forwarding_and_load_use.svg)

ID (not EX) forwards, in the order EX, MEM, WB, register file (ID spec 7.4):

| Producer | Seen by ID as | Stall |
| --- | --- | --- |
| ALU, M (1 cycle), CSR read, link, FP (when finished) | `ex_result`, same cycle | 0 |
| Instruction in EX is busy (divide, FP, `MUL_LAT` = 2) | `ex_busy` = 1 | ID waits until `ex_busy` = 0, then takes `ex_result` in that same cycle |
| Load or atomic in EX | `ex_is_load` | ID waits 1 cycle (load-use), then takes the data from MEM, section 8.2 |

**EX guarantee:** whenever `valid` = 1, `ex_busy` = 0 and the instruction is not a load, `ex_result` equals the value that goes to rd. ID depends on this.

FP results are included, because the FPU is blocking.

### 6.3 `wb_sel` conversion

ID has four result sources (ALU, memory, PC link, CSR). MEM has two (00 `alu_result`, 01 LSU data). EX merges link, CSR, M and FP results into `ex_mem_alu_result`, so:

| ID `wb_sel` (ID spec 3.4) | `ex_mem_wb_sel` |
| --- | --- |
| 00 ALU, 10 PC link, 11 CSR | 00 |
| 01 memory | 01 |

### 6.4 Memory fields (to the LSU)

| LSU input | Value |
| --- | --- |
| `ex_lsu_read` | `mem_read`, or `amo_en` and `amo_op` is not SC (00011) |
| `ex_lsu_write` | `mem_write`, or `amo_en` and `amo_op` is not LR (00010) |
| `ex_lsu_size` | `funct3[1:0]` for loads and stores, 10 for LR, SC, AMO |
| `ex_lsu_unsigned` | `funct3[2]` |
| `ex_lsu_addr` | the address (`rs1 + imm`) |
| `ex_lsu_wdata` | `rs2_data` (not modified; ID already forwarded it) |

---

## 7. Stall, flush and busy rules

### 7.1 `ex_busy`

| Instruction in EX | `ex_busy` |
| --- | --- |
| Single-cycle ones (ALU, MUL with `MUL_LAT` = 1, branch, jump, CSR, load/store address) | always 0 |
| MUL with `MUL_LAT` = 2 | 1 in the first cycle, 0 in the second |
| DIV, REM | 1 in cycles 1 to 32, 0 in cycle 33 |
| FP | 1 until the last cycle, 0 in the last cycle |

In the last cycle, `ex_result` is valid and `ex_busy` is 0, so the instruction leaves EX at the end of that cycle. ID forwards `ex_result` in that same cycle.

![Divide](img/03_divide_stall.svg)

### 7.2 Behaviour table

| Condition | EX does | EX/MEM gets | ID/EX register |
| --- | --- | --- | --- |
| Normal | Executes | The instruction (`ex_mem_valid` = 1) | Loads the next instruction |
| `ex_busy` = 1 | Keeps working on the same instruction | A bubble (`ex_mem_valid` = 0) | **Holds** |
| `ex_stall` = 1, MEM is waiting (`lsu_resp_stall`) | Holds. A running multi-cycle unit finishes and keeps its result | Holds | **Holds** |
| `ex_stall` = 1, request not accepted yet (`lsu_req_stall`) | Holds the memory instruction | A bubble | **Holds** |
| `ex_kill` = 1 | The instruction has no side effect; the older one is about to flush it | Does not matter: it is flushed when the older one commits, one or two cycles later | Loads |
| `ex_flush` = 1 | Kills the instruction. Divider and FPU abort. No CSR write, no redirect, no flag update | A bubble | Loaded with a bubble or the next instruction, as the controller decides |
| `valid` = 0 | Idle | A bubble | Loads |

> **ID/EX must hold, not take a bubble, while EX is busy or stalled.** A bubble is right for a load-use stall (EX is free). While a divide sits in EX, a bubble written into ID/EX would erase the divide. So the register enable is `~ex_busy & ~ex_stall`, driven by the controller (ID spec 3.3, CTRL spec).

### 7.3 Priority

`ex_flush` over everything. Then `ex_stall` over `ex_busy` completion (the result waits in the unit). `ex_busy` over a new instruction entering EX.

### 7.4 Interrupt latency

The worst time EX can add before an interrupt is taken:

| Situation | Without `ex_flush` | With `ex_flush` |
| --- | --- | --- |
| Divide in EX | up to 33 cycles | 1 cycle (divide dropped, re-run after MRET) |
| FDIV or FSQRT in EX | up to 19 cycles | 1 cycle |

REQ-CORE-006 and REQ-IRQ-002 ask for an interrupt entry latency of at most 100 cycles, also with a divide in flight. Both columns are within that, but the right-hand column is what makes the divider "interruptible". The controller raises `ex_flush` for an accepted interrupt (CTRL spec).

---

## 8. Cycle counts

"Cycles in EX" is how long the instruction occupies EX. "Seen by the program" is the full cost, counting stalls and bubbles. All numbers assume no stall in IF and no bus waiting.

### 8.1 Per instruction

| Instruction | Cycles in EX | Seen by the program | CV32E40P |
| --- | --- | --- | --- |
| RV32I integer, LUI, AUIPC | 1 | 1 | 1 |
| MUL, MULH, MULHSU, MULHU | `MUL_LAT` = 1 | 1 | 1 (mul), 5 (the others) |
| DIV, DIVU, REM, REMU | 33 (fixed) | 33 | 3 to 35 |
| Branch not taken | 1 | 1 | 1 |
| Branch taken | 1 | 3 (4 for a 32-bit target that is not word-aligned) | 3 |
| JAL, JALR | 1 | 3 (4 in the same case) | 2 (taken in ID) |
| FENCE.I | 1 | 3 (controller redirect) | 2 |
| CSR, ordinary | 1 | 1 | 1 |
| CSR, status CSR | 1 | 4 (controller halt) | 4 |
| CSR, PMP write | 1 | 4 (redirect one cycle after the write) | not present |
| Load, store, LR, SC, AMO | 1, 2 or 4 (request cycles, MEM spec 1.5) | Same, plus bus wait cycles | 1 |
| FADD, FSUB, FMUL, FMA family | `1 + FPU_ADDMUL_LAT` = 2 | 2 | 1 to `FPU_ADDMUL_LAT` + 1 |
| FSGNJ*, FMIN, FMAX, FEQ, FLT, FLE, FCLASS, FCVT | `1 + FPU_OTHERS_LAT` = 2 | 2 | 1 to `FPU_OTHERS_LAT` + 1 |
| FDIV, FSQRT | at most 19 | at most 19 | 1 to 19 |
| ECALL, EBREAK, MRET, WFI, FENCE | 1 | trap unit and MEM decide | n/a |

### 8.2 Hazard cost

| Case | Extra cycles | Where it is handled |
| --- | --- | --- |
| ALU result used by the next instruction | 0 | ID forwarding from `ex_result` |
| Result used 2 or 3 instructions later | 0 | ID forwarding from MEM, WB |
| MUL (`MUL_LAT` = 1) result used next | 0 | Same as ALU |
| CSR read result used next | 0 | `ex_result` |
| Result of a multi-cycle unit used next | 0 beyond the unit's own time | `ex_busy`: ID waits, then forwards |
| Load result used by the next instruction | **1** | ID stall; the data is forwarded from MEM (ID spec 8.1, MEM spec decision 6, REQ-CORE-004) |
| JALR using a register written by the previous instruction | 0 | ID already forwards the register value into `rs1_data` |

### 8.3 Worst-case EX time per instruction (for REQ-CORE-005)

| Class | Worst case in EX | Variable? |
| --- | --- | --- |
| Integer, MUL class, CSR, branch, jump | 1 | no |
| Load, store, atomic | 4 request cycles in a tightly coupled memory; more on the bus (MEM spec 1.5) | with bus waiting only |
| Divide, remainder | 33 | no |
| FP add, mul, fma, other | 2 | no |
| FP divide, square root | 19 | possibly (FPnew), to be confirmed |

---

## 9. Exceptions and precise state

EX itself creates no exceptions; the LSU can report a rule-check fault for the memory instruction in EX, and EX stores it in the EX/MEM exception fields. An instruction that already carries an exception from IF or ID (`exc_valid` = 1) is passed on unchanged and is made harmless:

| What | Rule |
| --- | --- |
| Result | `ex_mem_reg_write` = 0 |
| Memory | `ex_lsu_valid` = 0, so the LSU sends no request |
| Units | Divider and FPU are not started |
| Redirect, strobes | None |
| CSR file | No write, no flag update |

**Precise CSR and flag writes.** Our core has faults found after ID (PMP faults in EX, bus and ECC errors in MEM). A younger CSR write in EX must therefore not take effect if an older instruction in MEM or WB faults. While an older load is still waiting for its answer, `ex_stall` holds the CSR instruction, so the answer is always known first. The controller raises `ex_kill`, and EX gates `csr_we_o` and `fflags_we_o` with it (ID spec 8.5). Everything else EX does changes no architectural state until it moves on, so it needs no extra protection.

**Trap PC.** The trap unit needs the PC of the oldest instruction that did not finish. When an interrupt is accepted, that is the instruction in EX: MEM and WB finish, EX and younger are thrown away, and `mepc` = `ex_pc` (CTRL spec). EX is never stopped in the middle of a memory request.

---

## 10. Timing paths and power

### 10.1 Paths that decide the clock

| # | Path | Why it matters |
| --- | --- | --- |
| P1 | ID/EX register, comparator, `redirect_valid`, IF address mux, PMP, ITCM address | IF critical path (IF spec D2). Two bubbles only if this fits in one cycle |
| P2 | ID/EX register, target adder, `redirect_pc`, same IF path | Same path, the target side |
| P3 | ID/EX register, ALU, result mux, `ex_result`, ID forwarding mux, ID/EX register | A loop through two stages in one cycle. Likely the longest ordinary path |
| P4 | ID/EX register, 33 x 33 multiplier, result mux, `ex_result`, ID forwarding | The reason `MUL_LAT` exists |
| P5 | ID/EX register, FPU stage | The reason the FPU latencies exist |
| P6 | ID/EX register, ALU adder, LSU region and PMP check, `data_req`, memory address | Needed for the 1-cycle load-use (MEM spec decision 6). Same kind of path as P2 |
| P7 | Memory answer (`data_rvalid`, `data_err`), `lsu_resp_stall` / `mem_exc_valid`, controller `ex_stall` / `ex_kill`, `redirect_valid`, IF address mux, PMP, ITCM address | Starts at a memory output and ends at a memory input in one cycle. The same `ex_kill` also gates `data_req` |

The fallbacks: register the redirect (+1 cycle on every taken branch, P1 and P2), `MUL_LAT` = 2 (P4), more FPU pipeline registers (P5), the request moved back to MEM with a 2-cycle load-use (P6), `ex_kill` left out of `redirect_valid` (P7: IF fetches a wrong address for a cycle or two, then the trap redirect corrects it). They are decided after the first synthesis at the slowest corner.

### 10.2 Power

| Technique | Effect |
| --- | --- |
| Hold operands of MUL, DIV and FPU at 0 unless their enable is 1 | Idle units do not toggle |
| FPU clock enable off when nothing runs | FPU idle power near zero |
| Divider registers clocked only while the divide runs | No power outside divides |
| One shared multiplier for all four multiply instructions | One array, one clock |
| No predictor, no non-blocking FPU buffering | Less logic and state |

`ex_idle` lets the controller confirm that EX is empty before WFI gates the clock.

---

## 11. Summary against CV32E40P

| Topic | CV32E40P | Our EX | Same? |
| --- | --- | --- | --- |
| Branch decision | EX | EX | yes |
| Taken branch cost | 3 cycles | 3 cycles | yes |
| Jump taken | ID, 2 cycles | EX, 3 cycles | **no** (REQ-CORE-003) |
| ALU, 1-cycle integer | 1 | 1 | yes |
| `mul` | 1 cycle | 1 cycle | yes |
| `mulh*` | 5 cycles | 1 cycle (`MUL_LAT`) | **no** (determinism) |
| Divide | 3 to 35 | 33 fixed | **no** (determinism) |
| Zfinx | optional, outside, non-blocking | wrapped, blocking | **no** (determinism, verification bugs) |
| FPU latency parameters | `FPU_ADDMUL_LAT`, `FPU_OTHERS_LAT`, default 0 | same names, default 1 | names yes, values no |
| CSR access | 4 for status CSRs, else 1 | same | yes |
| Forwarding | into ID | into ID | yes |
| FENCE.I | jump in ID | controller redirect | **no** (IF spec) |
| Atomics, PMP data check | none in core, in LSU | MEM | n/a |

---

## 12. Verification checklist

- [ ] Each of the 12 ALU operations against a reference model, including shift amounts 0 and 31, and SLT with equal operands.
- [ ] All six branch conditions, taken and not taken, with equal, less and greater operands, signed and unsigned corners.
- [ ] JAL and JALR: target, bit 0 cleared on JALR, `pc_link` is PC+2 for a 16-bit instruction and PC+4 for a 32-bit one.
- [ ] `redirect_valid` is a single-cycle pulse, even when `ex_stall` holds the branch for several cycles.
- [ ] Taken branch costs exactly 3 cycles (4 for a 32-bit target that is not word-aligned); not taken costs 1; wrong-path instructions leave no side effect.
- [ ] MUL, MULH, MULHSU, MULHU: signed and unsigned corner values (`0x80000000`, `0xFFFFFFFF`, 0, 1); same cycle count for all four.
- [ ] DIV, DIVU, REM, REMU: divide by zero, `-2^31 / -1`, small and large operands; always 33 cycles; `ex_busy` pattern as in 7.1.
- [ ] `ex_flush` during every cycle of a divide and an FP operation: no result, no flag, no CSR change; the instruction re-runs correctly after MRET.
- [ ] FP: the 22 operations, all five flags, all rounding modes, FMA with three operands; latency matches the parameters.
- [ ] CSRRW, CSRRS, CSRRC with register and immediate sources; rs1 = x0 and rd = x0 cases; `ex_kill` suppresses the write.
- [ ] A PMP CSR write raises `ex_pmp_csr_wr` once; FENCE.I raises `ex_fence_i` once; neither raises `redirect_valid`.
- [ ] `ex_lsu_read` and `ex_lsu_write` for loads, stores, LR, SC and every AMO; size and unsigned from `funct3`.
- [ ] `ex_result` equals the value written to rd for every non-load instruction when `ex_busy` = 0.
- [ ] ID/EX holds, and does not take a bubble, while `ex_busy` or `ex_stall` is 1 (system-level test with ID).
- [ ] An exception carried from IF or ID produces no side effect in EX.
- [ ] Cycle counts match section 8 under the performance counters.

---

## 13. Open issues

"Proposed" is what this spec assumes until the team decides.

| # | Question | Proposed answer | Who must agree |
| --- | --- | --- | --- |
| 1 | **Load-use stall** | Decided 2026-12-21: 1 cycle. The LSU sends the request from EX and the data arrives in MEM | Closed |
| 2 | **ID/EX hold** while EX is busy or stalled | Decided 2026-12-21: enable = `~ex_busy & ~ex_stall`; bubbles only for load-use, halt and flush | Closed |
| 3 | **Divider time.** Fixed 33 cycles or early exit 3 to 35 | Decided 2026-12-21: fixed 33 (`DIV_EARLY_EXIT` = 0) | Closed |
| 4 | **Multiplier.** One 33 x 33 array with all four instructions in 1 cycle, or CV32E40P-style (MUL 1, MULH* 5) | One array, `MUL_LAT` = 1. Fallbacks: `MUL_LAT` = 2, then CV32E40P style | EX, PPA |
| 5 | **FPU latency and FDIV/FSQRT time.** The values 1, 1 and 19 are not synthesis results | Start with 1, 1; blocking; confirm after synthesis; write the values into REQ-CORE-005 | EX, PPA |
| 6 | **EX/MEM fields**, `wb_sel` encoding, `exc_cause` width | Decided 2026-12-21: section 3.5; `wb_sel` 00 = ALU, 01 = LSU; `exc_cause` 5 bits everywhere | Closed |
| 7 | Where operands are forwarded | Decided 2026-12-21: into ID. MEM and WB specs updated | Closed |
| 8 | Extra cycle for a 32-bit branch target at an address ending in `10` | Decided 2026-12-21: REQ-CORE-003 now allows it | Closed |
| 9 | FENCE.I and PMP CSR writes | Decided 2026-12-21: the controller redirects; FENCE.I in the same cycle, PMP writes one cycle later | Closed |
| 10 | Encodings of `alu_op`, `alu_src_a`, `alu_src_b`, `wb_sel` and `fp_op` | Decided 2026-12-22: the section 4.1 values are accepted; all of them are listed in ID spec 3.4 | Closed |
| 11 | LR, SC and AMO have no immediate | Decided 2026-12-21: ID sends `imm` = 0 | Closed |
| 12 | JAL and JALR target | Decided 2026-12-21: EX uses its own adder. ID spec updated | Closed |
| 13 | FP results on `ex_result` | Decided 2026-12-21: included. ID spec updated | Closed |
| 14 | Kill signal for older exceptions | Decided 2026-12-21: `ex_kill`, driven by the controller (was `csr_kill`) | Closed |
| 15 | MUL, FPU and divider timing depend on the PDK corner | Decide after first synthesis; keep parameters | PPA |
| 16 | Interrupt taken while EX holds an instruction | Decided 2026-12-21: the controller raises `ex_flush`, MEM and WB finish, `mepc` = `ex_pc` | Closed |

---

## 14. References

1. `requirements.md`: REQ-CORE-001 to 007, REQ-ISA-005, REQ-PPA-001, REQ-PPA-006, REQ-IRQ-002.
2. `04-microarchitecture-design/id-stage/ID (Decode) Stage Specification.md`: 3.2 outputs, 4.7 Zfinx, 7.4 forwarding, 8 hazards, 8.5 CSR and status CSRs, 9 illegal instructions, 10 control table.
3. `04-microarchitecture-design/mem-stage/mem_stage.md`: 1.1, 1.5, 3.3, 3.6.
4. `04-microarchitecture-design/if-stage/IF (Fetch) Stage Specification.md`: D2 redirect timing, D9 no prediction, fence.i, `redirect_valid_i`, `icache_inv_i`.
5. CV32E40P User Manual, Release v1.8.3: Chapter 12 (Pipeline Details), Table 12.1 (cycle counts), Table 5.7 (formal-verification issues), the FPU parameters.
6. CV32E40P RTL: `cv32e40p_ex_stage.sv`, `cv32e40p_alu_div.sv`, `cv32e40p_mult.sv`, `cv32e40p_fp_wrapper.sv`, `cv32e40p_cs_registers.sv`.
7. RISC-V Unprivileged ISA, 2025-05-08: RV32I, M (division rules), Zicsr (Table 7), Zfinx, Zifencei.
