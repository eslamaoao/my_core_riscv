# ID (Decode) Stage Specification

Dec 24, 2026 (first version Dec 16) · @Islam Ashraf

> **Master copy:** this Markdown file. The PDF next to it is generated from it; edit this file, never the PDF.

## 1. Scope and baseline

The ID stage decodes one 32-bit instruction per cycle for an RV32IMAC + Zfinx + Zicsr + Zifencei core with M and U modes, a 5-stage in-order pipeline and a 100 MHz clock. These choices come from the Review 01 core specification deck (12 Dec 2026). The reference core is OpenHW **CV32E40P**, from its User Manual and RTL.

| Item | Choice from Review 01 | Effect on the decode stage |
| --- | --- | --- |
| Instruction set | RV32IMAC + Zfinx + Zicsr + Zifencei | 90 instructions and 27 compressed forms to decode (section 4) |
| Pipeline | 5 stages: IF, ID, EX, MEM, WB, in order | ID decodes, reads registers, forwards results and detects hazards; EX executes |
| Privilege | M + U modes, PMP with 8 regions | ID must reject MRET and M-mode CSRs in U mode |
| Clock | 100 MHz (200 MHz stretch) | ID has one 10 ns cycle; the compressed expander stays in IF |
| Memory | 128 KB ITCM, 64 KB DTCM | Fetch and load data arrive in one cycle, so load-use costs 1 cycle |
| Software | Bare metal + FreeRTOS | Needs precise illegal-instruction traps and CSR access checks |

**In scope:** instruction decoder, immediate generator, register file, forwarding muxes, hazard detection and illegal-instruction detection.

**Out of scope:** the compressed expander (it sits in IF, section 6), the CSR file and trap unit (WB spec) and the [pipeline controller](../pipeline-controller/pipeline_controller.md). They appear only where ID connects to them.

**Reference core used throughout:**

|  | CV32E40P (reference) | Our core |
| --- | --- | --- |
| Pipeline | 4 stages: IF, ID, EX, WB | 5 stages: IF, ID, EX, MEM, WB |
| ISA | RV32IMC + F or Zfinx, Zicntr, Zicsr, Zifencei, custom Xcv | RV32IMAC + Zfinx, Zicsr, Zifencei, no custom extensions |
| Atomics (A) | Only through a hidden RTL parameter, not in the manual | Required |
| Privilege modes | M only | M + U |
| Where jumps are taken | ID | EX (all jumps and branches) |
| Where forwarding happens | Into ID | Into ID (same as CV32E40P, section 7.4) |
| Register file | 3 read, 2 write ports | 3 read, 1 write port (section 7) |

## 2. Overview

ID has five blocks: the decoder, the immediate generator, the register file, the forwarding muxes and the hazard unit. In one 10 ns cycle it decodes the instruction from IF/ID, reads rs1, rs2 and rs3, replaces any stale value with a newer result from EX, MEM or WB, builds the immediate and checks for hazards. It then writes one record into ID/EX with final operand values, or a bubble when it must stall. ID is purely combinational between the IF/ID and ID/EX registers. This follows CV32E40P, which also reads three registers and forwards into ID.

### 2.1 Where ID sits in the pipeline

![ID in the 5-stage pipeline](id-stage-context.svg)

Read it left to right: one instruction moves IF → ID → EX → MEM → WB through the pipeline registers (dark bars). Five wires come back into ID:

| Wire | Colour | From | Meaning |
| --- | --- | --- | --- |
| `id_stall` | red | ID to IF | ID cannot finish this cycle. The controller holds the PC and IF/ID (`if_stall_i` in the IF spec) |
| `flush`, `halt` | red | Controller to ID | `flush`: a taken branch, jump or trap, so throw away the instruction in ID. `halt`: hold the instruction in ID while a status CSR instruction finishes (section 8.5) |
| EX result | green | EX to ID | Forwarded to ID if the instruction in ID needs it (section 7.4). If EX holds a load, its data does not exist yet: stall 1 cycle (section 8.1) |
| MEM result | green | MEM to ID | Forwarded to ID, including load data (section 7.4) |
| WB write | green | WB to ID | Written into the register file, and forwarded to ID in the same cycle (section 7.4) |

### 2.2 Inside ID

![ID stage blocks and connections](id-stage-blocks.svg)

How to read it:

1. **Black arrows run left to right only.** The instruction enters from IF/ID on the left and every result leaves into ID/EX on the right. No wire crosses another.
2. **Blue boxes are the ID blocks.** The decoder is the only block that looks at the raw instruction; it feeds the other blocks:

   | Block | Input | Sends to ID/EX | Section |
   | --- | --- | --- | --- |
   | Immediate generator | instruction bits and `imm_sel` | `imm` | 5 |
   | Register file | read addresses rs1, rs2, rs3 | (to the forwarding muxes) | 7 |
   | Forwarding muxes | register values, plus results from EX, MEM and WB | `rs1_data`, `rs2_data`, `rs3_data` | 7.4 |
   | Hazard unit | `uses_rs1/2/3` and the source register numbers | `valid` (0 = bubble) | 8 |
   | Decoder | `instr` from IF/ID, CSR values | all control signals, `rd` and exception information | 4, 9, 10 |

3. **Orange dashed boxes are inputs from outside ID**: CSR file (privilege, TW, rounding mode), EX/MEM/WB results (forwarding and register write), controller (flush, halt) and EX (load check, busy).
4. **The red box is the only output that does not go to ID/EX**: `id_stall` back to IF. `csr_status` travels in ID/EX with the instruction, and the controller watches it there.

CV32E40P also keeps its controller FSM inside ID; in our core the controller is a separate block. The forwarding muxes are inside ID in both cores.

## 3. Interface: inputs and outputs

The IF spec (Appendix A) lists the same IF/ID signals with its own output names, for example `id_instr_raw_o` for `if_instr_orig` and `id_pc_o` for `if_pc`.

ID takes one instruction from the IF/ID register and produces one ID/EX record: final operand values (after forwarding), the immediate and the control signals for EX, MEM and WB. It also sends a stall back to IF.

### 3.1 Inputs

| Signal | Width (bits) | From | Meaning | CV32E40P equivalent |
| --- | --- | --- | --- | --- |
| `if_valid` | 1 | IF/ID | 1 = real instruction, 0 = bubble | `instr_valid_i` |
| `if_instr` | 32 | IF/ID | Instruction, already expanded to 32 bits | `instr_rdata_i` |
| `if_instr_orig` | 32 | IF/ID | Original bits (low 16 used if compressed), kept for mtval | none (only the expanded word) |
| `if_is_compressed` | 1 | IF/ID | 1 = came from a 16-bit instruction, so the link value is PC+2 | `is_compressed_i` |
| `if_illegal_c` | 1 | IF/ID | Expander found a reserved 16-bit encoding | `illegal_c_insn_i` |
| `if_fetch_fault` | 1 | IF/ID | The fetch failed (PMP, no memory at the address, ITCM or flash error) | `instr_err` / PMP signals |
| `if_fault_addr` | 32 | IF/ID | Address that failed; becomes `exc_tval` | none |
| `if_fault_cause` | 2 | IF/ID | Why the fetch failed (IF spec, section 16). For debug and simulation only, not sent to EX | none |
| `if_fault_vec` | 1 | IF/ID | The fault happened on a CLIC vector-table read | none |
| `if_pc` | 32 | IF/ID | Address of this instruction | `pc_id_i` |
| `wb_we` | 1 | WB | Register write enable | `regfile_we_wb_i` |
| `wb_rd` | 5 | WB | Register being written | `regfile_waddr_wb_i` |
| `wb_data` | 32 | WB | Value being written; also a forwarding source (7.4) | `regfile_wdata_wb_i` |
| `ex_valid` | 1 | ID/EX | Instruction in EX is real | internal |
| `ex_is_load` | 1 | ID/EX | Instruction in EX is a load, LR, SC or AMO | `data_req_ex_i` |
| `ex_rd` | 5 | ID/EX | Destination of the instruction in EX | `regfile_alu_waddr_fw_i` |
| `ex_reg_write` | 1 | ID/EX | Instruction in EX will write rd (already 0 when rd = x0) | `regfile_alu_we_fw_i` |
| `ex_result` | 32 | EX | Result the instruction in EX produces this cycle (ALU, multiply/divide, FPU, CSR read, link address); not valid for loads or while `ex_busy` = 1 | `regfile_alu_wdata_fw_i` |
| `mem_reg_write` | 1 | EX/MEM | Instruction in MEM will write rd (0 for a bubble) | none (CV32E40P has no MEM stage) |
| `mem_rd` | 5 | EX/MEM | Destination of the instruction in MEM | none |
| `mem_result` | 32 | MEM | Its result: the EX result carried along, or the load data for a load | none |
| `ex_busy` | 1 | EX | Divider or FPU is still working | `ex_ready_i` (inverted) |
| `flush` | 1 | Controller | Taken branch, jump, trap or FENCE.I: discard the instruction in ID | controller FSM (inside ID) |
| `halt` | 1 | Controller | Status CSR instruction still in EX, MEM or WB: hold the instruction in ID and send a bubble (8.5) | `halt_id_o` from the controller |
| `priv_mode` | 2 | CSR file | Current privilege mode: 11 = M, 00 = U | `current_priv_lvl_i` |
| `frm` | 3 | CSR file | Dynamic FP rounding mode, for the Zfinx illegal check | `frm_i` |
| `mstatus_tw` | 1 | CSR file | mstatus.TW (Timeout Wait): 1 = WFI in U mode is illegal (section 4.4) | none (CV32E40P has no U mode) |
| `mcounteren` | 3 | CSR file | Low bits of mcounteren: \[0\] CY, \[1\] TM, \[2\] IR. 1 = U mode may read that counter (check 6, section 9.1) | `mcounteren_i` |

### 3.2 Outputs to the ID/EX register

| Signal | Width (bits) | Meaning | Used in |
| --- | --- | --- | --- |
| `valid` | 1 | 0 = bubble (stall, flush or reset) | all later stages |
| `pc` | 32 | Instruction address | EX (AUIPC, branch target, JAL), trap unit |
| `pc_link` | 32 | PC+2 or PC+4, the value JAL and JALR write to rd | EX |
| `rs1_data` | 32 | Final value of rs1, after forwarding (7.4) | EX |
| `rs2_data` | 32 | Final value of rs2, after forwarding | EX (operand, and store data for the LSU) |
| `rs3_data` | 32 | Final value of rs3, after forwarding; Zfinx FMA only | EX (FPU) |
| `rd` | 5 | Destination register number | WB; comes back to ID as `ex_rd` / `mem_rd` / `wb_rd` for forwarding |
| `imm` | 32 | Sign-extended immediate | EX |
| `alu_op` | 4 | ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND, PASS\_A, PASS\_B (12 values). Encoding: 3.4 | EX |
| `alu_src_a` | 2 | rs1, PC or zero | EX |
| `alu_src_b` | 1 | rs2 or imm | EX |
| `branch` | 1 | Conditional branch; type is in `funct3` | EX |
| `jal` | 1 | 1 = JAL (jump to PC + imm) | EX |
| `jalr` | 1 | 1 = JALR (jump to rs1 + imm) | EX |
| `funct3` | 3 | Branch condition, load/store size and sign | EX |
| `md_en` | 1 | 1 = M-extension instruction | EX |
| `md_op` | 3 | Which one: MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU (equals funct3) | EX |
| `fp_en` | 1 | 1 = Zfinx instruction | EX |
| `fp_op` | 5 | Which Zfinx operation (one of the 22 in section 4.7). Encoding: 3.4 | EX |
| `fp_rm` | 3 | Final rounding mode: the rm field, or `frm` when rm = 111 (dynamic) | EX |
| `mem_read` | 1 | 1 = load | EX (LSU request) |
| `mem_write` | 1 | 1 = store | EX (LSU request) |
| `amo_en` | 1 | 1 = LR, SC or AMO instruction | EX (LSU request) |
| `amo_op` | 5 | Which one: inst\[31:27\] (section 4.6) | EX (LSU request) |
| `amo_aq` | 1 | Acquire ordering bit, inst\[26\] | None: one hart, in order, so EX ignores it |
| `amo_rl` | 1 | Release ordering bit, inst\[25\] | None, as `amo_aq` |
| `csr_en` | 1 | 1 = CSR instruction | EX |
| `csr_op` | 2 | Write, set or clear (funct3\[1:0\]) | EX |
| `csr_imm` | 1 | 1 = source is the 5-bit immediate uimm, 0 = source is rs1 | EX |
| `csr_status` | 1 | Status CSR instruction (8.5); travels with it to WB, and the controller raises `halt` while EX, MEM or WB holds one. CV32E40P: `csr_status_o` | Controller |
| `csr_addr` | 12 | CSR address, inst\[31:20\] | EX |
| `csr_we` | 1 | 1 = the CSR is really written (section 4.3) | EX, which passes it to the CSR file |
| `csr_re` | 1 | 1 = the CSR is really read (section 4.3) | EX, which passes it to the CSR file |
| `reg_write` | 1 | Write rd at WB; already 0 when rd = x0 | WB |
| `wb_sel` | 2 | Result from ALU, memory, PC link or CSR (encoding: 3.4). EX reduces it to two sources (EX spec 6.3) | EX |
| `fence` | 1 | 1 = FENCE (memory ordering) | None: accesses are already in order. Passed on to MEM |
| `fence_i` | 1 | 1 = FENCE.I (instruction-fetch flush) | EX, which raises `ex_fence_i` to the controller |
| `ecall` | 1 | 1 = ECALL | trap unit |
| `ebreak` | 1 | 1 = EBREAK | trap unit |
| `mret` | 1 | 1 = MRET | trap unit |
| `wfi` | 1 | 1 = WFI | trap unit |
| `exc_valid` | 1 | This instruction must trap | trap unit |
| `exc_cause` | 5 | 1 = instruction access fault, 2 = illegal instruction | trap unit |
| `exc_tval` | 32 | Value for mtval: `if_fault_addr` for a fetch fault, the instruction bits for an illegal instruction | trap unit |
| `exc_vec` | 1 | The fetch fault happened on a CLIC vector-table read (`if_fault_vec`) | trap unit |

### 3.3 Output to IF

| Signal | Width (bits) | Meaning |
| --- | --- | --- |
| `id_stall` | 1 | 1 = load-use hazard, or EX is busy. The controller holds the PC and the IF/ID register |

**What goes into ID/EX during a stall** (the controller drives the register):

| Reason | ID/EX register |
| --- | --- |
| Load-use (8.1) or `halt` (8.5) | Gets a **bubble** (`valid` = 0) |
| EX is busy (divide, FPU) or the load/store unit is waiting | **Holds** its instruction. A bubble here would erase the instruction in EX |

Like CV32E40P, ID sends final register values, with forwarding already applied. CV32E40P also applies the immediate and PC selection in ID (`alu_operand_a_ex_o`, `alu_operand_b_ex_o`); our ID sends `imm`, `pc` and the `alu_src_a` / `alu_src_b` selects, and EX picks the ALU inputs. All ID/EX outputs are grouped into one SystemVerilog struct, `id_ex_t`, so adding a field touches one place.

### 3.4 Encodings of the control fields

These values are shared by ID and EX and go into one SystemVerilog package, so no stage types them by hand. The ALU codes are the ones the EX spec proposed (EX spec 4.1).

| `alu_op` | Operation | `alu_op` | Operation |
| --- | --- | --- | --- |
| 0000 | ADD | 0110 | SRL |
| 0001 | SUB | 0111 | SRA |
| 0010 | SLL | 1000 | OR |
| 0011 | SLT | 1001 | AND |
| 0100 | SLTU | 1010 | PASS\_A |
| 0101 | XOR | 1011 | PASS\_B |

| Field | 00 | 01 | 10 | 11 |
| --- | --- | --- | --- | --- |
| `alu_src_a` | rs1 | PC | zero | not used |
| `alu_src_b` (1 bit) | 0 = rs2 | 1 = imm |  |  |
| `wb_sel` | ALU, multiply/divide or FPU result | memory | PC link | CSR old value |
| `csr_op` (= funct3\[1:0\]) | not used | write | set | clear |

`fp_op` follows the order of the table in section 4.7:

| `fp_op` | Instruction | `fp_op` | Instruction |
| --- | --- | --- | --- |
| 00000 | FADD.S | 01011 | FCVT.WU.S |
| 00001 | FSUB.S | 01100 | FCVT.S.W |
| 00010 | FMUL.S | 01101 | FCVT.S.WU |
| 00011 | FDIV.S | 01110 | FEQ.S |
| 00100 | FSQRT.S | 01111 | FLT.S |
| 00101 | FSGNJ.S | 10000 | FLE.S |
| 00110 | FSGNJN.S | 10001 | FCLASS.S |
| 00111 | FSGNJX.S | 10010 | FMADD.S |
| 01000 | FMIN.S | 10011 | FMSUB.S |
| 01001 | FMAX.S | 10100 | FNMSUB.S |
| 01010 | FCVT.W.S | 10101 | FNMADD.S |

Where the control table (section 10) says "none", ID sends 0 and EX ignores the field. `md_op` is funct3 and `amo_op` is inst\[31:27\], so they need no table.

## 4. Supported instructions and encodings

ID decodes 90 32-bit instructions and IF expands 27 compressed forms into them. Encodings follow the RISC-V Unprivileged ISA 20250508. Field names: `opcode` = inst\[6:0\], `rd` = inst\[11:7\], `funct3` = inst\[14:12\], `rs1` = inst\[19:15\], `rs2` = inst\[24:20\], `funct7` = inst\[31:25\]. Every field shown must match; any other value is illegal (section 9).

| Extension | Count | CV32E40P |
| --- | --- | --- |
| RV32I base | 40 | Yes |
| Zifencei | 1 | Yes |
| Zicsr | 6 | Yes |
| Privileged (MRET, WFI) | 2 | Yes (also URET/DRET; no U mode) |
| M | 8 | Yes |
| A | 11 | Hidden RTL parameter only |
| Zfinx | 22 | Yes, with `FPU=1, ZFINX=1` |
| C (Zca) | 27 forms | Yes |

### 4.0 How to read the encoding tables

Every instruction is 32 bits split into fields. The opcode (bits 6:0) says which family the instruction is in and which layout (format) the other bits follow. funct3 (3 bits, 14:12) and funct7 (7 bits, 31:25) are named after their width; they pick the exact instruction inside the family.

![Instruction formats: 10 layouts, bit 31 to bit 0](instruction-formats.svg)

*Instruction formats: 10 layouts, bit 31 to bit 0. Every format keeps opcode, rd, funct3, rs1 and rs2 in the same bits.*

The decoder reads the fields in order: opcode first, then funct3, then funct7 only when funct3 is not enough (ADD and SUB share opcode 0110011 and funct3 000; funct7 0000000 = ADD, 0100000 = SUB). rs1, rs2 and rd sit in the same bits in every format, so ID can start the register read before it knows the instruction.

A field with 3 bits has 8 possible values, but a family may use fewer. Branches use 6 of the 8 funct3 values; funct3 = 010 or 011 with the branch opcode is not an instruction, so the decoder flags it as illegal (section 9). That is what "funct3 010 and 011 are illegal" means in the tables below.

| Format | Sections that use it |
| --- | --- |
| R-type | 4.1 (ADD to AND), 4.5 (M), 4.7 (most Zfinx) |
| I-type | 4.1 (ADDI, loads, JALR, FENCE, ECALL, EBREAK), 4.2 (FENCE.I) |
| I-type shift | 4.1 (SLLI, SRLI, SRAI) |
| S-type | 4.1 (stores) |
| B-type | 4.1 (branches) |
| U-type | 4.1 (LUI, AUIPC) |
| J-type | 4.1 (JAL) |
| CSR | 4.3 (Zicsr) |
| Atomic | 4.6 (A extension) |
| R4-type | 4.7 (FMADD.S, FMSUB.S, FNMSUB.S, FNMADD.S) |

### 4.1 RV32I base (40)

| Instruction | Type | opcode | funct3 | funct7 / fixed bits | Notes |
| --- | --- | --- | --- | --- | --- |
| LUI | U | 0110111 |  |  | rd = imm |
| AUIPC | U | 0010111 |  |  | rd = PC + imm |
| JAL | J | 1101111 |  |  | rd = PC+4 (PC+2 if compressed) |
| JALR | I | 1100111 | 000 |  | rd = PC+4; PC = (rs1 + imm) with bit 0 cleared |
| BEQ | B | 1100011 | 000 |  |  |
| BNE | B | 1100011 | 001 |  |  |
| BLT | B | 1100011 | 100 |  |  |
| BGE | B | 1100011 | 101 |  |  |
| BLTU | B | 1100011 | 110 |  |  |
| BGEU | B | 1100011 | 111 |  | funct3 010 and 011 are illegal |
| LB | I | 0000011 | 000 |  |  |
| LH | I | 0000011 | 001 |  |  |
| LW | I | 0000011 | 010 |  |  |
| LBU | I | 0000011 | 100 |  |  |
| LHU | I | 0000011 | 101 |  | funct3 011, 110, 111 are illegal |
| SB | S | 0100011 | 000 |  |  |
| SH | S | 0100011 | 001 |  |  |
| SW | S | 0100011 | 010 |  | other funct3 are illegal |
| ADDI | I | 0010011 | 000 |  | ADDI x0, x0, 0 is NOP |
| SLTI | I | 0010011 | 010 |  |  |
| SLTIU | I | 0010011 | 011 |  |  |
| XORI | I | 0010011 | 100 |  |  |
| ORI | I | 0010011 | 110 |  |  |
| ANDI | I | 0010011 | 111 |  |  |
| SLLI | I | 0010011 | 001 | 0000000 | shamt = inst\[24:20\]; any other funct7 is illegal |
| SRLI | I | 0010011 | 101 | 0000000 |  |
| SRAI | I | 0010011 | 101 | 0100000 |  |
| ADD | R | 0110011 | 000 | 0000000 |  |
| SUB | R | 0110011 | 000 | 0100000 |  |
| SLL | R | 0110011 | 001 | 0000000 |  |
| SLT | R | 0110011 | 010 | 0000000 |  |
| SLTU | R | 0110011 | 011 | 0000000 |  |
| XOR | R | 0110011 | 100 | 0000000 |  |
| SRL | R | 0110011 | 101 | 0000000 |  |
| SRA | R | 0110011 | 101 | 0100000 |  |
| OR | R | 0110011 | 110 | 0000000 |  |
| AND | R | 0110011 | 111 | 0000000 | funct7 0000001 = M extension |
| FENCE | I | 0001111 | 000 | fm, pred, succ | FENCE.TSO and PAUSE decode as FENCE; unused fields ignored |
| ECALL | I | 1110011 | 000 | whole word 0x00000073 |  |
| EBREAK | I | 1110011 | 000 | whole word 0x00100073 |  |

### 4.2 Zifencei (1)

| Instruction | opcode | funct3 | Notes |
| --- | --- | --- | --- |
| FENCE.I | 0001111 | 001 | Flushes IF and ID, refetches the next instruction. CV32E40P does this as a jump to PC+4 |

### 4.3 Zicsr (6)

Format: CSR (section 4.0). All use opcode 1110011; the CSR address is inst\[31:20\]. ID must work out whether the CSR is really written or read, because a write to a read-only CSR is illegal only when it really writes.

| Instruction | opcode | funct3 | Writes the CSR | Reads the CSR |
| --- | --- | --- | --- | --- |
| CSRRW | 1110011 | 001 | Always | Only if rd is not x0 |
| CSRRS | 1110011 | 010 | Only if rs1 is not x0 | Always |
| CSRRC | 1110011 | 011 | Only if rs1 is not x0 | Always |
| CSRRWI | 1110011 | 101 | Always | Only if rd is not x0 |
| CSRRSI | 1110011 | 110 | Only if uimm (inst\[19:15\]) is not 0 | Always |
| CSRRCI | 1110011 | 111 | Only if uimm is not 0 | Always |

### 4.4 Privileged (2) and illegal system encodings

| Instruction | Whole word | Rule |
| --- | --- | --- |
| MRET | 0x30200073 | Legal in M mode, illegal in U mode |
| WFI | 0x10500073 | Legal in M mode. In U mode: legal when `mstatus_tw` = 0, illegal when `mstatus_tw` = 1 |
| SRET, URET, SFENCE.VMA, DRET | various | Illegal: no S mode, no N extension, no debug mode in this baseline |

**Why WFI follows mstatus.TW.** The RISC-V Privileged Architecture lets mstatus.TW = 1 make WFI in a lower privilege mode trap as illegal if it does not finish within an implementation-defined time limit. Our time limit is 0 cycles, so ID decides at decode time: U-mode WFI with `mstatus_tw` = 1 is illegal straight away. With `mstatus_tw` = 0 and no S mode, U-mode WFI is allowed. The Unprivileged ISA (20250508, Zawrs chapter) notes that WFI "on many systems may promptly cause an illegal-instruction exception if used at U-mode", which is the behaviour we get when FreeRTOS sets TW = 1. CV32E40P has no U mode, so it has no equivalent check.

### 4.5 M extension (8)

Format: R-type (section 4.0). All use opcode 0110011 and funct7 0000001; funct3 picks the operation.

| Instruction | Format | opcode | funct3 | funct7 |
| --- | --- | --- | --- | --- |
| MUL | R | 0110011 | 000 | 0000001 |
| MULH | R | 0110011 | 001 | 0000001 |
| MULHSU | R | 0110011 | 010 | 0000001 |
| MULHU | R | 0110011 | 011 | 0000001 |
| DIV | R | 0110011 | 100 | 0000001 |
| DIVU | R | 0110011 | 101 | 0000001 |
| REM | R | 0110011 | 110 | 0000001 |
| REMU | R | 0110011 | 111 | 0000001 |

### 4.6 A extension (11)

Format: Atomic (section 4.0). All use opcode 0101111 and funct3 010. funct5 = inst\[31:27\] selects the operation; inst\[26\] = aq and inst\[25\] = rl are passed to EX, which does not need them (one hart, in order).

| Instruction | Format | opcode | funct3 | funct5 (inst\[31:27\]) | Notes |
| --- | --- | --- | --- | --- | --- |
| LR.W | Atomic | 0101111 | 010 | 00010 | rs2 must be 00000 |
| SC.W | Atomic | 0101111 | 010 | 00011 |  |
| AMOSWAP.W | Atomic | 0101111 | 010 | 00001 |  |
| AMOADD.W | Atomic | 0101111 | 010 | 00000 |  |
| AMOXOR.W | Atomic | 0101111 | 010 | 00100 |  |
| AMOAND.W | Atomic | 0101111 | 010 | 01100 |  |
| AMOOR.W | Atomic | 0101111 | 010 | 01000 |  |
| AMOMIN.W | Atomic | 0101111 | 010 | 10000 |  |
| AMOMAX.W | Atomic | 0101111 | 010 | 10100 |  |
| AMOMINU.W | Atomic | 0101111 | 010 | 11000 |  |
| AMOMAXU.W | Atomic | 0101111 | 010 | 11100 |  |

### 4.7 Zfinx (22)

Format: R-type, or R4-type for the last four rows (section 4.0). Single precision, operands in the integer registers. inst\[26:25\] = 00 (single precision). `rm` = funct3 is the rounding mode where shown.

| Instruction | opcode | funct7 | rs2 field | funct3 |
| --- | --- | --- | --- | --- |
| FADD.S | 1010011 | 0000000 | rs2 | rm |
| FSUB.S | 1010011 | 0000100 | rs2 | rm |
| FMUL.S | 1010011 | 0001000 | rs2 | rm |
| FDIV.S | 1010011 | 0001100 | rs2 | rm |
| FSQRT.S | 1010011 | 0101100 | 00000 | rm |
| FSGNJ.S | 1010011 | 0010000 | rs2 | 000 |
| FSGNJN.S | 1010011 | 0010000 | rs2 | 001 |
| FSGNJX.S | 1010011 | 0010000 | rs2 | 010 |
| FMIN.S | 1010011 | 0010100 | rs2 | 000 |
| FMAX.S | 1010011 | 0010100 | rs2 | 001 |
| FCVT.W.S | 1010011 | 1100000 | 00000 | rm |
| FCVT.WU.S | 1010011 | 1100000 | 00001 | rm |
| FCVT.S.W | 1010011 | 1101000 | 00000 | rm |
| FCVT.S.WU | 1010011 | 1101000 | 00001 | rm |
| FEQ.S | 1010011 | 1010000 | rs2 | 010 |
| FLT.S | 1010011 | 1010000 | rs2 | 001 |
| FLE.S | 1010011 | 1010000 | rs2 | 000 |
| FCLASS.S | 1010011 | 1110000 | 00000 | 001 |
| FMADD.S | 1000011 | rs3 = inst\[31:27\], inst\[26:25\] = 00 | rs2 | rm |
| FMSUB.S | 1000111 | same | rs2 | rm |
| FNMSUB.S | 1001011 | same | rs2 | rm |
| FNMADD.S | 1001111 | same | rs2 | rm |

Illegal under Zfinx: FLW (opcode 0000111), FSW (0100111), FMV.X.W, FMV.W.X, and any inst\[26:25\] other than 00. The last four rows read three registers (rs1, rs2, rs3); the register file's third read port reads rs3 (section 7.1).

### 4.8 C extension (27 forms)

IF expands each to the 32-bit instruction shown; ID never sees 16-bit code. `rd'`, `rs1'`, `rs2'` are 3-bit fields for x8 to x15.

| Quadrant inst\[1:0\] | inst\[15:13\] | Compressed | Becomes | Illegal when |
| --- | --- | --- | --- | --- |
| 00 | 000 | C.ADDI4SPN | addi rd', x2, nzuimm | nzuimm = 0 (includes 0x0000) |
| 00 | 010 | C.LW | lw rd', off(rs1') |  |
| 00 | 110 | C.SW | sw rs2', off(rs1') |  |
| 00 | 001, 011, 101, 111 | C.FLD, C.FLW, C.FSD, C.FSW | none | Always: no D, and Zfinx has no FP loads |
| 00 | 100 | reserved | none | Always |
| 01 | 000 | C.NOP / C.ADDI | addi rd, rd, nzimm |  |
| 01 | 001 | C.JAL | jal x1, off |  |
| 01 | 010 | C.LI | addi rd, x0, imm |  |
| 01 | 011 | C.ADDI16SP (rd = 2) | addi x2, x2, nzimm | nzimm = 0 |
| 01 | 011 | C.LUI (rd not 0 or 2) | lui rd, nzimm | nzimm = 0 |
| 01 | 100 | C.SRLI, C.SRAI | srli / srai rd', rd', shamt | inst\[12\] = 1 |
| 01 | 100 | C.ANDI | andi rd', rd', imm |  |
| 01 | 100 | C.SUB, C.XOR, C.OR, C.AND | sub / xor / or / and rd', rd', rs2' | inst\[12\] = 1 (RV64 forms) |
| 01 | 101 | C.J | jal x0, off |  |
| 01 | 110 | C.BEQZ | beq rs1', x0, off |  |
| 01 | 111 | C.BNEZ | bne rs1', x0, off |  |
| 10 | 000 | C.SLLI | slli rd, rd, shamt | inst\[12\] = 1 |
| 10 | 010 | C.LWSP | lw rd, off(x2) | rd = 0 |
| 10 | 110 | C.SWSP | sw rs2, off(x2) |  |
| 10 | 100 | C.JR | jalr x0, 0(rs1) | rs1 = 0 |
| 10 | 100 | C.MV | add rd, x0, rs2 |  |
| 10 | 100 | C.EBREAK | ebreak |  |
| 10 | 100 | C.JALR | jalr x1, 0(rs1) |  |
| 10 | 100 | C.ADD | add rd, rd, rs2 |  |
| 10 | 001, 011, 101, 111 | C.FLDSP, C.FLWSP, C.FSDSP, C.FSWSP | none | Always |
| 11 | any | 32-bit instruction | passed through | inst\[4:2\] = 111 (48-bit or longer) |

The decoder constants are generated from the official `riscv/riscv-opcodes` repository, not typed by hand.

## 5. Immediate formats

The immediate generator builds all five formats in parallel from the 32-bit instruction and the decoder picks one with `imm_sel`. The sign bit is always inst\[31\], so sign extension never waits for the format choice. Compressed immediates never reach this block, because IF has already expanded them.

| Format | Used by | 32-bit immediate (SystemVerilog) | Range |
| --- | --- | --- | --- |
| I | OP-IMM, loads, JALR | `{{21{i[31]}}, i[30:20]}` | -2048 to +2047 |
| S | Stores | `{{21{i[31]}}, i[30:25], i[11:7]}` | -2048 to +2047 |
| B | Branches | `{{20{i[31]}}, i[7], i[30:25], i[11:8], 1'b0}` | -4096 to +4094, even |
| U | LUI, AUIPC | `{i[31:12], 12'b0}` | upper 20 bits |
| J | JAL | `{{12{i[31]}}, i[19:12], i[20], i[30:21], 1'b0}` | about +/-1 MB, even |
| Z (CSR) | CSRRWI, CSRRSI, CSRRCI | `{27'b0, i[19:15]}` | 0 to 31, zero-extended |

Which instruction bit lands in each immediate bit:

| Format | imm\[31\] | imm\[30:20\] | imm\[19:12\] | imm\[11\] | imm\[10:5\] | imm\[4:1\] | imm\[0\] |
| --- | --- | --- | --- | --- | --- | --- | --- |
| I | i\[31\] | i\[31\] | i\[31\] | i\[31\] | i\[30:25\] | i\[24:21\] | i\[20\] |
| S | i\[31\] | i\[31\] | i\[31\] | i\[31\] | i\[30:25\] | i\[11:8\] | i\[7\] |
| B | i\[31\] | i\[31\] | i\[31\] | i\[7\] | i\[30:25\] | i\[11:8\] | 0 |
| U | i\[31\] | i\[30:20\] | i\[19:12\] | 0 | 0 | 0 | 0 |
| J | i\[31\] | i\[31\] | i\[19:12\] | i\[20\] | i\[30:25\] | i\[24:21\] | 0 |

`imm_sel` encoding: 000 = I, 001 = S, 010 = B, 011 = U, 100 = J, 101 = Z.

**CV32E40P comparison:** CV32E40P selects with `imm_b_mux_sel` (IMMB\_I, IMMB\_S, IMMB\_U, IMMB\_PCINCR and extra formats for its custom Xcv instructions). It builds the B and J immediates in a separate jump-target adder in ID, because it takes jumps there. Our core resolves jumps and branches in EX, so B and J go to EX through the same `imm` field.

## 6. RVC expander location: IF

The compressed expander sits at the end of IF, after the fetch aligner and before the IF/ID register. This is where CV32E40P puts it: its manual says "the IF stage also pre-decodes RVC instructions into RV32I base instructions", and its IF/ID register stores the expanded word.

| Core | Expander location |
| --- | --- |
| CV32E40P (reference) | IF |
| Ibex | IF |
| VeeR EL2 | IF (fetch aligner) |
| Rocket | Start of ID |
| CVA6 | ID |

Reasons for IF:

1. IF already reads inst\[1:0\] to choose PC+2 or PC+4 and to realign instructions that cross a 32-bit word.
2. ID is the busiest stage: decoder, register file read, immediate generator, forwarding muxes and hazard check all share its 10 ns.
3. The decoder, immediate generator and hazard logic only ever see 32-bit instructions, so there is one decode table and one set of field positions.

IF passes these extra fields to ID with each instruction:

| Field | Why ID needs it |
| --- | --- |
| `is_compressed` | C.JAL and C.JALR write PC+2, not PC+4, to rd |
| `instr_orig` | mtval on an illegal-instruction trap holds the original 16-bit encoding |
| `illegal_c` | The expander found a reserved 16-bit encoding; ID raises it as an illegal instruction |

If IF fails timing at 100 MHz, the expander moves to the start of ID (Rocket's arrangement). The IF/ID fields stay the same, so nothing else changes.

## 7. Register file and forwarding

The register file has 31 flip-flop registers (x1 to x31), 3 read ports and 1 write port. x0 always reads 0. A value that an older instruction has computed but not yet written is taken from the pipeline by the forwarding muxes in ID (section 7.4), as in CV32E40P.

| Item | Our core | CV32E40P (reference) |
| --- | --- | --- |
| Registers | x1 to x31, 32 bits each (992 flip-flops) | x1 to x31; with Zfinx no separate FP bank |
| Read ports | 3 (a = rs1, b = rs2, c = rs3), read in ID | 3 (a, b, c), read in ID |
| Write ports | 1, written on the clock edge at the end of WB | 2: ALU/MUL/DIV/FPU results from EX, load data from WB |
| x0 | Not stored; reads return 0; writes dropped | "Statically bound to 0 … does not contain any sequential logic" |
| WB write seen by ID in the same cycle | Yes, through the WB input of the forwarding muxes (7.4) | Yes, the same way: forwarding muxes in ID "to avoid the need of a write-through register file" (User Manual 12.1) |
| Reset | Array not reset; x1 to x31 are unknown after reset | x1 to x31 are reset to 0 (`cv32e40p_register_file_ff.sv`) |

### 7.1 Read ports and the Zfinx three-operand instructions

FMADD.S, FMSUB.S, FNMSUB.S and FNMADD.S use the R4 format: three source registers rs1, rs2 and rs3 = inst\[31:27\] (Unprivileged ISA 20250508, "F" chapter, fused multiply-add). With Zfinx all three come from the integer register file.

Like CV32E40P ("three read ports and two write ports", User Manual, Register File chapter; `raddr_c_i` in `cv32e40p_id_stage.sv`), our register file has a third read port, c, that always reads inst\[31:27\]. The decoder sets `uses_rs3` = 1 only for the four fused multiply-adds; for every other instruction port c's value is ignored.

So a fused multiply-add is an ordinary 1-cycle instruction in ID: all three operands are read and forwarded in the same cycle, and ID holds no state of its own.

| Port | Address | Used when |
| --- | --- | --- |
| a | inst\[19:15\] (rs1) | `uses_rs1` = 1 |
| b | inst\[24:20\] (rs2) | `uses_rs2` = 1 |
| c | inst\[31:27\] (rs3) | `uses_rs3` = 1 (Zfinx FMA only) |

### 7.2 x0 handling

x0 is enforced in two places:

1. **Storage:** no register exists for x0; the read mux returns 32'b0 when the address is 0.
2. **Decode:** `reg_write = dec_reg_write & (rd != 0)`. The hazard and forwarding logic then only check `reg_write`, and an instruction that "writes" x0 (for example `addi x0, x5, 1`) can never forward a wrong value.

### 7.3 Same-cycle write and read

The register file is written on the rising clock edge at the end of WB. In that same cycle, ID may be reading the register being written; the register still holds the old value. ID gets the new value from the WB input of the forwarding muxes (7.4), not from a bypass inside the register file. This is CV32E40P's arrangement.

The textbook method of writing on the falling edge halves the time available and is avoided.

### 7.4 Forwarding into ID

**The problem.** An instruction in ID reads its registers before older instructions have written them:

```asm
add  x5, x1, x2      # A
sub  x6, x5, x3      # B: needs A's x5 while A is still in EX
```

**The fix.** Each operand (rs1, rs2, rs3) passes through a forwarding mux in ID. The mux compares the source register with the destination of each older instruction still in the pipeline and takes the newest matching result:

| Priority | Source | Value | Condition (rs1 shown; same for rs2 and rs3) | CV32E40P |
| --- | --- | --- | --- | --- |
| 1 (newest) | EX | `ex_result` | `ex_valid && ex_reg_write && ex_rd == rs1` and EX is not a load | `SEL_FW_EX`, `regfile_alu_wdata_fw_i` |
| 2 | MEM | `mem_result` | `mem_reg_write && mem_rd == rs1` | none (no MEM stage) |
| 3 | WB | `wb_data` | `wb_we && wb_rd == rs1` | `SEL_FW_WB`, `regfile_wdata_wb_i` |
| 4 | Register file | port a | otherwise | `SEL_REGFILE` |

```
rs1_data = (uses_rs1 && rs1 != 0 && ex_fw_ok  && ex_rd  == rs1) ? ex_result  :
           (uses_rs1 && rs1 != 0 && mem_reg_write && mem_rd == rs1) ? mem_result :
           (uses_rs1 && rs1 != 0 && wb_we      && wb_rd  == rs1) ? wb_data    :
                                                                   rf_rdata_a;
// ex_fw_ok = ex_valid && ex_reg_write && !ex_is_load
```

- The order matters: if two older instructions both write x5, the younger of them (closest to ID) has the right value, so EX beats MEM beats WB.
- `rs1 != 0` and `reg_write` (which is 0 when rd = x0, 7.2) keep x0 reading as 0.
- `uses_rs1/2/3` stop immediate bits that happen to sit in the register fields from selecting a forwarded value. They save power and keep the waveform readable; correctness does not depend on them, because EX ignores an unused operand.
- A load in EX has no data yet, so it cannot forward; the hazard unit stalls instead (8.1). One cycle later the load is in MEM and its data is forwarded from `mem_result`. If the data is late (slow bus), the load/store unit stalls ID until it arrives.

**Example.** The three cases in one sequence:

| Cycle | ID | EX | MEM | WB | Where ID gets x5 |
| --- | --- | --- | --- | --- | --- |
| t | `sub x6, x5, x3` | `add x5, …` | | | EX: `ex_result` |
| t | `or x7, x5, x4` | `nop` | `add x5, …` | | MEM: `mem_result` |
| t | `and x8, x5, x9` | `nop` | `nop` | `add x5, …` | WB: `wb_data` |

The same three-way compare runs for rs3, so a fused multiply-add always gets the newest value of all three operands.

**Timing.** The longest path in ID becomes: EX result (ALU, multiplier or CSR read) → forwarding mux → ID/EX register. CV32E40P has the same path (`regfile_alu_wdata_fw_i` into the ID-stage operand muxes). At 100 MHz it fits in the 10 ns cycle; it is the first path to check in synthesis (open issue 6).

The MEM source has a long path too: DTCM read → ECC correction → load aligner → `mem_result` → forwarding mux → ID/EX register. The DTCM answer is corrected in the same cycle it arrives, so all of this shares one 10 ns cycle. It is checked in the same synthesis run (open issue 8).

## 8. Hazard detection

ID stalls for 1 cycle when the instruction in EX is a load whose result the instruction in ID needs. Every other data dependency is handled by the forwarding muxes in ID (7.4) with no stall, except the multi-cycle cases below.

### 8.1 Load-use rule

```
load_use = ex_valid && ex_is_load && ex_reg_write
        && ( (uses_rs1 && ex_rd == rs1)
          || (uses_rs2 && ex_rd == rs2)
          || (uses_rs3 && ex_rd == rs3) );
```

- `ex_is_load` = 1 for LB, LH, LW, LBU, LHU, LR.W, SC.W and all AMOs: they all write rd with data from memory.
- `ex_reg_write` is already 0 when rd = x0 (section 7.2), so a load to x0 never stalls.
- `uses_rs1` and `uses_rs2` come from the decoder. Without them, LUI, JAL, AUIPC and I-type instructions would stall for no reason, because their rs1/rs2 bit fields hold immediate bits.
- `uses_rs3` = 1 only for the four Zfinx fused multiply-adds; for every other instruction inst\[31:27\] is funct7 or immediate bits, not a register.

When `load_use` = 1:

1. Hold the PC and the IF/ID register.
2. Send a bubble to EX (`valid` = 0 in ID/EX).
3. On the next cycle the load is in MEM; its data arrives from the DTCM in that cycle and is forwarded to ID through `mem_result` (7.4).

Penalty: 1 cycle, the same as CV32E40P. The load address is sent to the memory from EX, so the data is back during MEM (MEM spec, decision 6), as in CV32E40P (request in EX, data in its WB).

### 8.2 All stall and flush conditions

| Condition | Action in ID | Cycles | CV32E40P |
| --- | --- | --- | --- |
| Load-use (8.1) | Stall, bubble to EX | 1 | 1 cycle, same rule |
| JALR uses a result from the previous instruction | No stall: the value is forwarded into ID and JALR resolves in EX | 0 | 1 cycle stall: CV32E40P takes jumps in ID |
| Divider busy (`ex_busy`) | Stall until EX is free; ID/EX holds, no bubble | 33 cycles in EX, fixed (EX spec 4.3) | 3 to 35 cycles for DIV/REM |
| FPU busy (`ex_busy`) | Stall until EX is free; ID/EX holds, no bubble | 2 cycles in EX, at most 19 for FDIV and FSQRT (EX spec 4.4) | 1 to 19 cycles, set by `FPU_*_LAT` |
| Zfinx FMA third operand | No stall: read on port c and forwarded (7.1) | 0 | 0 (third read port) |
| CSR read result | No stall: CSRs are read in EX and forwarded like an ALU result (8.5) | 0 | 1 cycle for most CSRs |
| CSR instruction on a status CSR (`csr_status`) | Controller raises `halt` while it is in EX, MEM and WB: ID holds the next instruction and sends bubbles (8.5) | 3 extra (4 in total) | 4 cycles for mstatus, mepc, mtvec, mcause, counters and others |
| `flush` (taken branch, jump, trap, MRET, FENCE.I) | Discard the instruction in ID, bubble to EX | 2-cycle branch penalty (3 when the target is a 32-bit instruction that is not word-aligned) | Branch taken costs 3 cycles, jump 2 |

### 8.3 Priority

1. `flush` beats `stall` and `halt`: a redirect from EX kills the instruction in ID even while it is stalled.
2. An instruction with `exc_valid` = 1 (illegal or fetch fault) never raises a load-use stall, because it reads no registers.
3. A bubble (`if_valid` = 0) never stalls.

### 8.4 Interrupt latency

Stalls add a few cycles, well inside the 100-cycle (1 µs) budget. The divider is the long case; an interrupt aborts it and it runs again after MRET (EX spec 4.3).

### 8.5 CSR access stage and status CSRs

**Decision:** every CSR instruction reads and writes its CSR in one step in **EX**, as in CV32E40P (`csr_access_ex_o` and `csr_op_ex_o` leave its ID stage into EX). The CSR file may physically sit next to WB, as the block diagram shows; what matters is the stage in which the access happens.

| Option | Dependent instruction after a CSR read | Verdict |
| --- | --- | --- |
| Read and write in EX | Result is `ex_result`, forwarded into ID like an ALU result: **0 stall** | **Chosen** (CV32E40P) |
| Read and write in WB | Result exists only at WB: needs a CSR-use stall of up to 2 cycles, like load-use | Slower interrupt handlers (`csrr` followed by use is common) |

**What ID does for a CSR instruction:**

1. Checks legality in ID: CSR exists, read-only write, privilege (section 9.1, checks 5 and 6). An illegal CSR instruction never reaches the CSR file.
2. Sends `csr_en`, `csr_op`, `csr_addr`, `csr_imm`, `csr_we` and `csr_re` to EX. `csr_we` and `csr_re` follow Table 7 of the Unprivileged ISA (Zicsr chapter): for example, CSRRS with rs1 = x0 does not write, and CSRRW with rd = x0 does not read.
3. Sets `csr_status` = 1 when the CSR is a **status CSR**, one whose change affects how younger instructions are decoded or executed.

**Status CSRs.** ID itself reads mstatus (TW, for WFI), mcounteren (U-mode counter reads) and frm (rounding mode) while it decodes. If a younger instruction were decoded while a write to one of these is still in EX, it would use the old value. CV32E40P solves this in its decoder and controller: the decoder raises `csr_status_o`, and the controller halts IF and ID (`halt_if_o`, `halt_id_o`) and walks through its `FLUSH_EX` and `FLUSH_WB` states until the CSR instruction has completed, with the comment "to prevent data hazard in the CSR registers" (`cv32e40p_controller.sv`). We do the same:

| Step | Cycle | What happens |
| --- | --- | --- |
| 1 | t | Status CSR instruction in ID: ID sets `csr_status` and sends it to EX normally |
| 2 | t+1 to t+3 | It is in EX, MEM, WB. The controller holds `halt` = 1: ID keeps the next instruction in IF/ID and sends bubbles |
| 3 | t+4 | The CSR write is done; the next instruction is decoded with the new value |

**The status CSRs in v1.** The list was checked against `cv32e40p_decoder.sv` on 2026-12-22 and cut to the CSRs that WB spec 2.1 implements:

| CSR | Status when | Why |
| --- | --- | --- |
| mstatus | read or written | Holds TW, which ID uses |
| mcounteren | read or written | ID uses it for check 6 |
| frm, fcsr | written only | ID uses frm for `fp_rm` and check 4 |
| mepc, mtvec, mcause | read or written | Same as CV32E40P |
| mcycle(h), minstret(h), mcountinhibit, cycle(h), instret(h) | read or written | Accurate counts, same as CV32E40P |
| mnxti | read or written | CLIC only, not in CV32E40P: an access can also change mstatus |

Every other CSR is not a status CSR, including fflags, mscratch, mtval, mtvt and mintthresh: ID does not use them, and the trap unit reads them directly from the CSR file. The PMP CSRs are not in the list either, because a PMP write is followed by a refetch (controller spec, section 5). Event counters (mhpmcounter, mhpmevent) do not exist in v1. Cost: 4 cycles for these CSR instructions, the same as CV32E40P (User Manual Table 12.1); every other CSR instruction takes 1.

**Requirement on the CSR file and trap unit (outside ID):** a CSR write in EX must be suppressed when an older instruction in MEM or WB has an exception, or is an ECALL, EBREAK, MRET or WFI, so the exception stays precise. The controller does this with `ex_kill`. It is enough because load and store errors are already known when the load or store is in MEM. CV32E40P does not need this rule, because all its exceptions are found in ID (User Manual Table 10.2: illegal instruction, breakpoint, ECALL). Our core also has PMP access faults on loads and stores, found after ID, so the rule is ours alone.

## 9. Illegal-instruction detection

Any encoding not listed in section 4 is illegal. ID combines seven checks into one `illegal` signal, blocks all side effects of the instruction and sends it down the pipe as an exception with mcause = 2. CV32E40P follows the same policy: it "raises an illegal instruction exception for any instruction … explicitly defined as being illegal … as well as for any instruction that is left undefined".

### 9.1 The seven checks

| # | Check | Where | Illegal when |
| --- | --- | --- | --- |
| 1 | Unknown encoding | Decoder | No row of section 4 matches opcode, funct3, funct7 and fixed fields (for example rs2 = 0 for LR.W, FSQRT.S, FCVT) |
| 2 | Reserved compressed encoding | IF expander, carried as `illegal_c` | Any case marked illegal in section 4.8, including 0x0000 |
| 3 | Long instruction | Decoder | inst\[1:0\] = 11 and inst\[4:2\] = 111 (48-bit or longer); also 0xFFFFFFFF |
| 4 | Zfinx rounding mode | Decoder + `frm` | rm = 101 or 110; or rm = 111 while frm = 101, 110 or 111 |
| 5 | CSR access | Decoder + CSR address check | CSR does not exist (the list is in WB spec 2.1); or `csr_we` = 1 on a read-only CSR (address bits \[11:10\] = 11) |
| 6 | CSR privilege | Decoder + `priv_mode` + `mcounteren` | U mode accesses a CSR whose address bits \[9:8\] are not 00; or U mode reads cycle(h) with `mcounteren[0]` = 0, or instret(h) with `mcounteren[2]` = 0. `mcounteren[1]` is for `time`, which is not decided yet (WB spec, open decision 3) |
| 7 | Privileged instruction | Decoder + `priv_mode` + `mstatus_tw` | MRET in U mode; WFI in U mode with `mstatus_tw` = 1; SRET, URET, SFENCE.VMA, DRET always |

### 9.2 What ID does with an illegal instruction

1. Forces these outputs to 0, so nothing changes state. The same is done for a fetch fault.
   - Execution: `reg_write`, `branch`, `jal`, `jalr`, `md_en`, `fp_en`, `mem_read`, `mem_write`, `amo_en`.
   - CSR: `csr_en`, `csr_we`, `csr_re`, `csr_status`.
   - System: `fence`, `fence_i`, `ecall`, `ebreak`, `mret`, `wfi`. Without this, an MRET in U mode would reach WB marked both as an exception and as a valid MRET.
2. Forces `uses_rs1`, `uses_rs2` and `uses_rs3` to 0, so it causes no stall and selects no forwarded value.
3. Sets `exc_valid` = 1, `exc_cause` = 2 and `exc_tval` = the original instruction bits (16 bits zero-extended for compressed code).
4. The trap unit takes the exception when the instruction reaches WB, after all older instructions have finished; younger ones are flushed.

If IF also reported `fetch_fault`, the fetch fault wins (`exc_cause` = 1, `exc_tval` = `if_fault_addr`) and the bits are not decoded, because they are not valid data. This is also the order in the RISC-V privileged specification.

### 9.3 Decoder coding rule

The decoder is a `unique case` (or a mask/match table) whose `default` branch sets `illegal` = 1. Anything not written into the table is illegal by construction. CV32E40P's decoder is written the same way: it clears all write enables and sets `illegal_insn_o` = 1 in every unmatched branch.

## 10. Decode control table

The decoder sets these control values for each group of instructions; everything not listed is 0. `reg_write` is shown before the rd = x0 rule clears it.

| Group | alu\_op | alu\_src\_a | alu\_src\_b | imm\_sel | uses rs1 / rs2 | reg\_write | wb\_sel | Other outputs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| LUI | PASS\_B | zero | imm | U | 0 / 0 | 1 | ALU |  |
| AUIPC | ADD | PC | imm | U | 0 / 0 | 1 | ALU |  |
| JAL | none (EX has its own target adder) | PC | imm | J | 0 / 0 | 1 | PC link | jal |
| JALR | none (EX has its own target adder) | rs1 | imm | I | 1 / 0 | 1 | PC link | jalr |
| Branches | none (EX has its own comparator, controlled by funct3) | rs1 | rs2 | B | 1 / 1 | 0 | none | branch, funct3 |
| Loads | ADD (address) | rs1 | imm | I | 1 / 0 | 1 | memory | mem\_read, funct3 |
| Stores | ADD (address) | rs1 | imm | S | 1 / 1 | 0 | none | mem\_write, funct3 |
| OP-IMM | from funct3 (+ funct7 for SRAI) | rs1 | imm | I | 1 / 0 | 1 | ALU |  |
| OP (R-type) | from funct3 + funct7 | rs1 | rs2 | none | 1 / 1 | 1 | ALU |  |
| M extension | none | rs1 | rs2 | none | 1 / 1 | 1 | ALU (MD result) | md\_en, md\_op = funct3 |
| A extension | ADD (address = rs1 + 0) | rs1 | imm (ID sends `imm` = 0) | none | 1 / 1 (LR: 1 / 0) | 1 | memory | amo\_en, amo\_op, aq, rl |
| Zfinx | none | rs1 | rs2 | none | 1 / 1 (one-operand ops: 1 / 0); FMA also uses rs3 | 1 (FEQ, FLT, FLE, FCLASS, FCVT.W also write rd) | ALU (FPU result) | fp\_en, fp\_op, fp\_rm |
| CSR (register) | PASS\_A | rs1 | none | none | 1 / 0 | 1 | CSR | csr\_en, csr\_op, csr\_we, csr\_re |
| CSR (immediate) | PASS\_B | zero | imm | Z | 0 / 0 | 1 | CSR | csr\_en, csr\_op, csr\_imm, csr\_we, csr\_re |
| FENCE | none |  |  |  | 0 / 0 | 0 | none | fence |
| FENCE.I | none |  |  |  | 0 / 0 | 0 | none | fence\_i (flush) |
| ECALL, EBREAK, MRET, WFI | none |  |  |  | 0 / 0 | 0 | none | ecall / ebreak / mret / wfi |
| Illegal | none |  |  |  | 0 / 0 | 0 | none | exc\_valid, exc\_cause = 2 |

**Notes:**

- `alu_op` has 12 values, so it is 4 bits wide. For CSR instructions EX takes the write data straight from `rs1_data` or `imm` (EX spec 4.6), so the PASS\_A / PASS\_B result is not used there.
- For JAL and JALR a separate adder in EX computes the jump target (EX spec 5.1); `pc_link` (PC+2 or PC+4) goes to rd. In CV32E40P the ALU computes PC+4 (`IMMB_PCINCR`) and a separate adder in ID computes the target.
- For branches, EX compares rs1 and rs2 with its own comparator and computes the target as PC + imm with the same adder.

### 10.1 Example decodes

| Instruction | Hex | alu\_op | src\_a | src\_b | imm | reg\_write | wb\_sel | mem |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| add x3, x1, x2 | 0x002081B3 | ADD | rs1 | rs2 | none | 1 | ALU | none |
| addi x3, x1, 5 | 0x00508193 | ADD | rs1 | imm | 5 | 1 | ALU | none |
| lw x5, 8(x6) | 0x00832283 | ADD | rs1 | imm | 8 | 1 | memory | read word |
| sw x5, 8(x6) | 0x00532423 | ADD | rs1 | imm | 8 | 0 | none | write word |
| beq x1, x2, +16 | 0x00208863 | none | rs1 | rs2 | 16 | 0 | none | none |
| lui x3, 0x12345 | 0x123451B7 | PASS\_B | zero | imm | 0x12345000 | 1 | ALU | none |
| addi x0, x1, 5 | 0x00508013 | ADD | rs1 | imm | 5 | **0** (rd = x0) | none | none |
| 0x00000000 | 0x00000000 | none |  |  |  | 0 | none | illegal, cause 2 |

## 11. Summary against CV32E40P

| Topic | Our ID stage | CV32E40P ID stage | Why we differ |
| --- | --- | --- | --- |
| Instruction set | RV32IMAC + Zfinx + Zicsr + Zifencei | RV32IMC + F/Zfinx + Zicsr + Zifencei + Xcv | A is required for FreeRTOS locks; no custom extensions |
| Privilege | M + U, with U-mode illegal checks | M only | Task isolation needs U mode and PMP |
| RVC expander | IF | IF | Same |
| Immediate | 6 formats, selected in ID, used in EX | More formats; jump target built in ID | Jumps resolve in EX |
| Register file | 3 read, 1 write port | 3 read, 2 write ports | One write port: all results, loads included, are written in WB |
| x0 | Not stored, reads 0 | Not stored, reads 0 | Same |
| Forwarding | Into ID, from EX, MEM and WB | Into ID, from EX and WB | Same method; we also forward from MEM, a stage CV32E40P does not have |
| Status CSRs | `csr_status`; controller halts ID for 3 cycles | `csr_status_o`; controller halts IF/ID through `FLUSH_EX` and `FLUSH_WB` | Same |
| Load-use | 1-cycle stall | 1-cycle stall | Same |
| JALR dependency | No stall | 1-cycle stall | Jumps resolve in EX |
| Illegal instructions | Default = illegal, mcause 2, mtval = bits | Default = illegal, mcause 2 | Same policy, plus U-mode checks |
| Controller | Separate block | Controller FSM inside ID | Keeps ID a pure decode block, easier to verify |

## 12. Verification checklist

- [ ] Every encoding in section 4 decodes legal; every other encoding decodes illegal (compare against a table generated from riscv-opcodes).
- [ ] All 65,536 16-bit encodings through the expander, compared against the Spike or Sail model.
- [ ] Assertion: `illegal` (or a fetch fault) implies that every output listed in 9.2, step 1, is 0.
- [ ] Assertion: a write to x0 never sets `reg_write`.
- [ ] Directed test: load followed by a dependent instruction stalls exactly 1 cycle.
- [ ] Directed test: an instruction whose rs1, rs2 or rs3 is written by the instruction 1, 2 or 3 places before it gets the new value from EX, MEM or WB (7.4 example).
- [ ] Directed test: two older instructions write the same register; ID takes the younger one's value (EX before MEM before WB).
- [ ] Directed test: an instruction writing x0 is never forwarded; reading x0 always returns 0.
- [ ] Directed test: FMA whose rs3 is written by a load just before it stalls 1 cycle, then gets the load data from MEM; FMA otherwise spends 1 cycle in ID.
- [ ] Directed test: WFI in U mode is illegal with `mstatus_tw` = 1 and legal with `mstatus_tw` = 0; WFI in M mode is always legal.
- [ ] Directed test: MRET in U mode gives `exc_valid` = 1 and `mret` = 0.
- [ ] Directed test: a U-mode read of cycle and of instret is legal when its `mcounteren` bit is 1 and illegal when it is 0; in M mode it is always legal.
- [ ] Directed test: `csrw mstatus` (setting TW) followed by WFI in U mode, and `csrw frm` followed by an FP instruction with rm = 111, are decoded with the new CSR value; `csr_status` is set and ID sends exactly 3 bubbles.
- [ ] Directed test: `csrr x5, mscratch` followed by `addi x6, x5, 1` has no stall.
- [ ] riscv-arch-test suites for I, M, A, C, Zicsr, Zifencei and Zfinx pass.

## 13. Open issues

| # | Question | Proposed answer | Decide by |
| --- | --- | --- | --- |
| 1 | Zfinx | Decided: included, as the README specifies | Closed |
| 2 | Register file ports and forwarding | Decided: 3 read ports and forwarding into ID, following CV32E40P (7.1, 7.4). Agreed with the EX owner | Closed |
| 3 | CSR access stage and status CSRs | Decided 2026-12-21: read and write in EX; `csr_status` plus controller `halt` (8.5). The status list was checked against `cv32e40p_decoder.sv` on 2026-12-22. Only mnxti depends on the CLIC version (WB spec, open decision 1) | Closed |
| 4 | Debug mode (DRET) | Illegal until debug is specified | When debug is specified |
| 5 | WFI in U mode | Specified: follow `mstatus_tw`, time limit 0 (4.4) | Review 02 |
| 6 | Timing of EX result → ID forwarding mux → ID/EX | Same path as CV32E40P; expected to fit 10 ns. Check first in synthesis | First synthesis run |
| 7 | Load data timing | Decided 2026-12-21: the address is sent from EX and the data arrives in MEM, so load-use is 1 cycle (MEM spec, decision 6) | Closed |
| 8 | Timing of DTCM → ECC → aligner → `mem_result` → ID forwarding mux → ID/EX | Expected to fit 10 ns. Fallback: do not forward load data from MEM, so load-use becomes 2 cycles (REQ-CORE-004 would change) | First synthesis run |
| 9 | Encodings of `alu_op`, `alu_src_a`, `alu_src_b`, `wb_sel` and `fp_op` | Decided 2026-12-22: section 3.4 | Closed |

## 14. References

- [RISC-V Unprivileged ISA, 20250508](https://github.com/riscv/riscv-isa-manual/releases)
- [RISC-V Privileged Architecture](https://github.com/riscv/riscv-isa-manual/releases)
- [CV32E40P User Manual](https://github.com/openhwgroup/cv32e40p/tree/master/docs/source): Pipeline Details, Register File, Instruction Fetch, Exceptions and Interrupts, FPU
- [CV32E40P RTL](https://github.com/openhwgroup/cv32e40p/tree/master/rtl): `cv32e40p_id_stage.sv`, `cv32e40p_decoder.sv`, `cv32e40p_controller.sv`, `cv32e40p_register_file_ff.sv`, `cv32e40p_if_stage.sv`
- [riscv-opcodes](https://github.com/riscv/riscv-opcodes)
- Review 01: Core Specification deck, 12 Dec 2026
