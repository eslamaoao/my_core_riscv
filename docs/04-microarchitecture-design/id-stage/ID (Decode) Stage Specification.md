# ID (Decode) Stage Specification

Dec 16, 2026 · @Islam Ashraf

> **Master copy:** this Markdown file. The PDF next to it is generated from it with `scripts/spec-pdf/build_spec_pdf.sh`; edit this file, then rebuild the PDF. Never edit the PDF by hand.

## 1. Scope and baseline

The ID stage decodes one 32-bit instruction per cycle for an RV32IMAC + Zfinx + Zicsr + Zifencei core with M and U modes, a 5-stage in-order pipeline and a 100 MHz clock. These choices come from the Review 01 core specification deck (12 Dec 2026). The reference core is OpenHW **CV32E40P**, from its User Manual and RTL.

| Item | Choice from Review 01 | Effect on the decode stage |
| --- | --- | --- |
| Instruction set | RV32IMAC + Zfinx + Zicsr + Zifencei | 90 instructions and 27 compressed forms to decode (section 4) |
| Pipeline | 5 stages: IF, ID, EX, MEM, WB, in order | ID decodes, reads registers and detects hazards; EX executes and forwards |
| Privilege | M + U modes, PMP with 8 regions | ID must reject MRET and M-mode CSRs in U mode |
| Clock | 100 MHz (200 MHz stretch) | ID has one 10 ns cycle; the compressed expander stays in IF |
| Memory | 128 KB ITCM, 64 KB DTCM | Fetch and load data arrive in one cycle, so load-use costs 1 cycle |
| Software | Bare metal + FreeRTOS | Needs precise illegal-instruction traps and CSR access checks |

**In scope:** instruction decoder, immediate generator, register file, hazard detection and illegal-instruction detection.

**Out of scope:** the compressed expander (it sits in IF, section 6), the forwarding unit (EX), the CSR file and the trap controller. They appear only where ID connects to them.

**Reference core used throughout:**

|  | CV32E40P (reference) | Our core |
| --- | --- | --- |
| Pipeline | 4 stages: IF, ID, EX, WB | 5 stages: IF, ID, EX, MEM, WB |
| ISA | RV32IMC + F or Zfinx, Zicntr, Zicsr, Zifencei, custom Xcv | RV32IMAC + Zfinx, Zicsr, Zifencei, no custom extensions |
| Atomics (A) | Only through a hidden RTL parameter, not in the manual | Required |
| Privilege modes | M only | M + U |
| Where jumps are taken | ID | EX (all jumps and branches) |
| Where forwarding happens | Into ID | Into EX |
| Register file | 3 read, 2 write ports | 2 read, 1 write port (section 7) |

## 2. Overview

ID has four blocks: the decoder, the immediate generator, the register file and the hazard unit. In one 10 ns cycle it decodes the instruction from IF/ID, reads rs1 and rs2, builds the immediate and checks for hazards. It then writes one record into ID/EX, or a bubble when it must stall. ID is combinational except for two small registers used only by the Zfinx fused multiply-adds, `fma_phase` and `rs3_hold` (section 7.1).

### 2.1 Where ID sits in the pipeline

![ID in the 5-stage pipeline](id-stage-context.svg)

Read it left to right: one instruction moves IF → ID → EX → MEM → WB through the pipeline registers (dark bars). Four wires come back into ID:

| Wire | Colour | From | Meaning |
| --- | --- | --- | --- |
| `id_stall` | red | ID to IF | ID cannot finish this cycle: IF keeps the same PC and IF/ID keeps the same instruction |
| `flush` | red | EX (controller) to ID | A taken branch, jump or trap: throw away the instruction in ID |
| Load check | green | EX to ID | Is the instruction in EX a load whose result ID needs now? If yes, stall 1 cycle (section 8.1) |
| Register write | green | WB to ID | WB writes rd into the register file inside ID; ID sees the new value in the same cycle (section 7.3) |

### 2.2 Inside ID

![ID stage blocks and connections](id-stage-blocks.svg)

How to read it:

1. **Black arrows run left to right only.** The instruction enters from IF/ID on the left and every result leaves into ID/EX on the right. No wire crosses another.
2. **Blue boxes are the ID blocks.** The decoder is the only block that looks at the raw instruction; it feeds the other blocks (the FMA hold is fed by the register file):

   | Block | Input | Sends to ID/EX | Section |
   | --- | --- | --- | --- |
   | Immediate generator | instruction bits and `imm_sel` | `imm` | 5 |
   | Register file | read addresses (rs1, rs2; rs3 during FMA phase 0) | `rs1_data`, `rs2_data` | 7 |
   | FMA hold | rs3 value from register file port a | `rs3_data` | 7.1 |
   | Hazard unit | `uses_rs1/2/3` and the source register numbers | `valid` (0 = bubble) | 8 |
   | Decoder | `instr` from IF/ID, CSR values | all control signals, `rd` and exception information | 4, 9, 10 |

3. **Orange dashed boxes are inputs from outside ID**: CSR file (privilege, TW, rounding mode), WB (register write), controller (flush) and EX (load check, busy).
4. **The red box is the only output that does not go to ID/EX**: `id_stall` back to IF.

CV32E40P also keeps its controller FSM and forwarding muxes inside ID; in our core those live in a separate controller and in EX.

## 3. Interface: inputs and outputs

ID takes one instruction from the IF/ID register and produces one ID/EX record: operand values, the immediate and the control signals for EX, MEM and WB. It also sends a stall back to IF.

### 3.1 Inputs

| Signal | Width (bits) | From | Meaning | CV32E40P equivalent |
| --- | --- | --- | --- | --- |
| `if_valid` | 1 | IF/ID | 1 = real instruction, 0 = bubble | `instr_valid_i` |
| `if_instr` | 32 | IF/ID | Instruction, already expanded to 32 bits | `instr_rdata_i` |
| `if_instr_orig` | 32 | IF/ID | Original bits (low 16 used if compressed), kept for mtval | none (only the expanded word) |
| `if_is_compressed` | 1 | IF/ID | 1 = came from a 16-bit instruction, so the link value is PC+2 | `is_compressed_i` |
| `if_illegal_c` | 1 | IF/ID | Expander found a reserved 16-bit encoding | `illegal_c_insn_i` |
| `if_fetch_fault` | 1 | IF/ID | Fetch bus error or PMP execute fault | `instr_err` / PMP signals |
| `if_pc` | 32 | IF/ID | Address of this instruction | `pc_id_i` |
| `wb_we` | 1 | WB | Register write enable | `regfile_we_wb_i` |
| `wb_rd` | 5 | WB | Register being written | `regfile_waddr_wb_i` |
| `wb_data` | 32 | WB | Value being written (also bypassed to the read ports) | `regfile_wdata_wb_i` |
| `ex_valid` | 1 | ID/EX | Instruction in EX is real | internal |
| `ex_is_load` | 1 | ID/EX | Instruction in EX is a load, LR, SC or AMO | `data_req_ex_i` |
| `ex_rd` | 5 | ID/EX | Destination of the instruction in EX | `regfile_waddr_ex_i` |
| `ex_busy` | 1 | EX | Divider or FPU is still working | `ex_ready_i` (inverted) |
| `flush` | 1 | Controller | Taken branch, jump, trap, FENCE.I or `csr_serialize`: discard the instruction in ID | controller FSM (inside ID) |
| `priv_m` | 1 | CSR file | 1 = M mode, 0 = U mode | `current_priv_lvl_i` |
| `frm` | 3 | CSR file | Dynamic FP rounding mode, for the Zfinx illegal check | `frm_i` |
| `mstatus_tw` | 1 | CSR file | mstatus.TW (Timeout Wait): 1 = WFI in U mode is illegal (section 4.4) | none (CV32E40P has no U mode) |

### 3.2 Outputs to the ID/EX register

| Signal | Width (bits) | Meaning | Used in |
| --- | --- | --- | --- |
| `valid` | 1 | 0 = bubble (stall, flush or reset) | all later stages |
| `pc` | 32 | Instruction address | EX (AUIPC, branch target, JAL), trap unit |
| `pc_link` | 32 | PC+2 or PC+4, the value JAL and JALR write to rd | EX |
| `rs1_data` | 32 | Value of rs1 after the WB bypass | EX |
| `rs2_data` | 32 | Value of rs2 after the WB bypass | EX, MEM (store data) |
| `rs3_data` | 32 | Value of rs3 from `rs3_hold`, for Zfinx FMA only (section 7.1) | EX (FPU) |
| `rs1` | 5 | Source register 1 number, for forwarding in EX | EX forwarding unit |
| `rs2` | 5 | Source register 2 number, for forwarding in EX | EX forwarding unit |
| `rs3` | 5 | Source register 3 number (Zfinx FMA only), for forwarding in EX | EX forwarding unit |
| `uses_rs1` | 1 | 1 = rs1 is a real register operand, so forwarding may replace it | EX forwarding unit |
| `uses_rs2` | 1 | 1 = rs2 is a real register operand | EX forwarding unit |
| `uses_rs3` | 1 | 1 = rs3 is a real register operand (Zfinx FMA only) | EX forwarding unit |
| `rd` | 5 | Destination register number | WB, hazard and forwarding logic |
| `imm` | 32 | Sign-extended immediate | EX |
| `alu_op` | 4 | ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND, PASS\_A, PASS\_B (12 values) | EX |
| `alu_src_a` | 2 | rs1, PC or zero | EX |
| `alu_src_b` | 1 | rs2 or imm | EX |
| `branch` | 1 | Conditional branch; type is in `funct3` | EX |
| `jal` | 1 | 1 = JAL (jump to PC + imm) | EX |
| `jalr` | 1 | 1 = JALR (jump to rs1 + imm) | EX |
| `funct3` | 3 | Branch condition, load/store size and sign | EX, MEM |
| `md_en` | 1 | 1 = M-extension instruction | EX |
| `md_op` | 3 | Which one: MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU (equals funct3) | EX |
| `fp_en` | 1 | 1 = Zfinx instruction | EX |
| `fp_op` | 5 | Which Zfinx operation (one of the 22 in section 4.7) | EX |
| `fp_rm` | 3 | Final rounding mode: the rm field, or `frm` when rm = 111 (dynamic) | EX |
| `mem_read` | 1 | 1 = load | MEM |
| `mem_write` | 1 | 1 = store | MEM |
| `amo_en` | 1 | 1 = LR, SC or AMO instruction | MEM |
| `amo_op` | 5 | Which one: inst\[31:27\] (section 4.6) | MEM |
| `amo_aq` | 1 | Acquire ordering bit, inst\[26\] | MEM |
| `amo_rl` | 1 | Release ordering bit, inst\[25\] | MEM |
| `csr_en` | 1 | 1 = CSR instruction | EX |
| `csr_op` | 2 | Write, set or clear (funct3\[1:0\]) | EX |
| `csr_imm` | 1 | 1 = source is the 5-bit immediate uimm, 0 = source is rs1 | EX |
| `csr_addr` | 12 | CSR address, inst\[31:20\] | EX |
| `csr_we` | 1 | 1 = the CSR is really written (section 4.3) | CSR file |
| `csr_re` | 1 | 1 = the CSR is really read (section 4.3) | CSR file |
| `csr_serialize` | 1 | CSR write to mstatus, frm or fcsr: flush and refetch after it (section 8.5) | Controller |
| `reg_write` | 1 | Write rd at WB; already 0 when rd = x0 | WB |
| `wb_sel` | 2 | Result from ALU, memory, PC link or CSR | WB |
| `fence` | 1 | 1 = FENCE (memory ordering) | MEM |
| `fence_i` | 1 | 1 = FENCE.I (instruction-fetch flush) | Controller |
| `ecall` | 1 | 1 = ECALL | trap unit |
| `ebreak` | 1 | 1 = EBREAK | trap unit |
| `mret` | 1 | 1 = MRET | trap unit |
| `wfi` | 1 | 1 = WFI | trap unit |
| `exc_valid` | 1 | This instruction must trap | trap unit |
| `exc_cause` | 4 | 1 = instruction access fault, 2 = illegal instruction | trap unit |
| `exc_tval` | 32 | Faulting instruction bits (mtval) | trap unit |

### 3.3 Output to IF

| Signal | Width (bits) | Meaning |
| --- | --- | --- |
| `id_stall` | 1 | Hold the PC and the IF/ID register; ID sends a bubble to EX |

CV32E40P computes the final ALU operands inside ID, with forwarding and the immediate already applied (`alu_operand_a_ex_o`, `alu_operand_b_ex_o`). Our ID sends raw register values plus mux selects, because our forwarding is in EX. All ID/EX outputs are grouped into one SystemVerilog struct, `id_ex_t`, so adding a field touches one place.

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

Format: Atomic (section 4.0). All use opcode 0101111 and funct3 010. funct5 = inst\[31:27\] selects the operation; inst\[26\] = aq and inst\[25\] = rl are passed to MEM.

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

Illegal under Zfinx: FLW (opcode 0000111), FSW (0100111), FMV.X.W, FMV.W.X, and any inst\[26:25\] other than 00. The last four rows read three registers (rs1, rs2, rs3); section 7 explains how the 2-port register file handles them.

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
2. ID is the busiest stage: decoder, register file read, immediate generator, hazard check and the WB bypass all share its 10 ns.
3. The decoder, immediate generator and hazard logic only ever see 32-bit instructions, so there is one decode table and one set of field positions.

IF passes these extra fields to ID with each instruction:

| Field | Why ID needs it |
| --- | --- |
| `is_compressed` | C.JAL and C.JALR write PC+2, not PC+4, to rd |
| `instr_orig` | mtval on an illegal-instruction trap holds the original 16-bit encoding |
| `illegal_c` | The expander found a reserved 16-bit encoding; ID raises it as an illegal instruction |

If IF fails timing at 100 MHz, the expander moves to the start of ID (Rocket's arrangement). The IF/ID fields stay the same, so nothing else changes.

## 7. Register file

The register file has 31 flip-flop registers (x1 to x31), 2 read ports and 1 write port. x0 always reads 0, and a WB write is visible to ID in the same cycle through a bypass mux.

| Item | Our core | CV32E40P (reference) |
| --- | --- | --- |
| Registers | x1 to x31, 32 bits each (992 flip-flops) | x1 to x31; with Zfinx no separate FP bank |
| Read ports | 2 (rs1, rs2), read in ID | 3 (a, b, c), read in ID |
| Write ports | 1, written at the end of WB | 2: ALU/MUL/DIV/FPU results from EX, load data from WB |
| x0 | Not stored; reads return 0; writes dropped | "Statically bound to 0 … does not contain any sequential logic" |
| WB write seen by ID in the same cycle | Yes, bypass mux inside the register file | Yes, through forwarding muxes in ID ("to avoid the need of a write-through register file") |
| Reset | Array not reset; x1 to x31 are unknown after reset | Same |

### 7.1 Read ports and the Zfinx three-operand instructions

FMADD.S, FMSUB.S, FNMSUB.S and FNMADD.S use the R4 format: three source registers rs1, rs2, rs3 = inst\[31:27\] (Unprivileged ISA 20250508, "F" chapter, fused multiply-add). With Zfinx all three come from the integer register file. CV32E40P adds a third read port for this ("three read ports and two write ports", User Manual, Register File chapter). Our core keeps 2 ports and spends 2 cycles in ID on these four instructions.

**The two phases.** A 1-bit register `fma_phase` says which half the instruction is in:

| Phase | Port a reads | Port b reads | ID does | `id_stall` | Sent to ID/EX |
| --- | --- | --- | --- | --- | --- |
| 0 | rs3 | unused | Store rs3's value in `rs3_hold`; set `fma_phase` = 1 | 1 | bubble |
| 1 | rs1 | rs2 | Normal decode, exactly like any 2-operand instruction | only for the usual reasons (8.2) | rs1\_data, rs2\_data, `rs3_data` = `rs3_hold` |

rs3 is read first so that phase 1 is an ordinary cycle: rs1 and rs2 get the normal WB bypass, load-use check and EX forwarding with no special case.

**The hold register.** ID has exactly two state elements, both added only for this case:

| Register | Width | Reset | Set | Cleared |
| --- | --- | --- | --- | --- |
| `fma_phase` | 1 | 0 | Phase 0 of a valid, legal FMA in ID that is not flushed | When the FMA leaves ID (`id_stall` = 0 in phase 1), or on `flush` |
| `rs3_hold` | 32 | not reset | Phase 0: loaded from port a (with the WB bypass) | n/a |

While `fma_phase` = 1, `rs3_hold` keeps watching the WB write port: if `wb_we` and `wb_rd` = rs3, it loads `wb_data`. Without this, a write that happens after phase 0 but before the FMA reaches EX would be lost:

| Cycle | ID | EX | MEM | WB | Where rs3 gets the newest value |
| --- | --- | --- | --- | --- | --- |
| t | FMA phase 0 (read rs3) | A | B | C | C: WB bypass into the read (7.3) |
| t+1 | FMA phase 1 | bubble | A | B | B: `rs3_hold` captures the WB write |
| t+2 | next | FMA | bubble | A | A: EX forwarding MEM/WB to EX on rs3 |

Because of row t+2, **the EX forwarding unit must compare rs3 too** (a third comparator and mux on the rs3 operand). ID sends `rs3` and `rs3_data` in ID/EX for this. If A is a load, its data is in MEM/WB at t+2, so no extra stall is needed (section 8.1).

Cost: 1 extra cycle per fused multiply-add, which is rare in control code. If the vision or DSP team needs fast FMA, a third read port can be added later (CV32E40P's arrangement); `fma_phase` and `rs3_hold` then disappear and nothing else in this section changes.

### 7.2 x0 handling

x0 is enforced in two places:

1. **Storage:** no register exists for x0; the read mux returns 32'b0 when the address is 0.
2. **Decode:** `reg_write = dec_reg_write & (rd != 0)`. The hazard and forwarding logic then only check `reg_write`, and an instruction that "writes" x0 (for example `addi x0, x5, 1`) can never forward a wrong value.

### 7.3 Same-cycle write and read

When WB writes register N and ID reads N in the same cycle, ID gets the new value:

```
rdata_a = (raddr_a == 0)                   ? 32'b0   :
          (wb_we && wb_rd == raddr_a)      ? wb_data : regs[raddr_a];
```

The same logic applies to port b. Without it, an instruction three places after the one producing a value would read the old value. With it, the EX forwarding unit needs only two paths: EX/MEM to EX and MEM/WB to EX.

The register file is written on the rising clock edge only. The textbook method of writing on the falling edge halves the time available and is avoided.

## 8. Hazard detection

ID stalls for 1 cycle when the instruction in EX is a load whose result the instruction in ID needs. All other data dependencies are handled by forwarding in EX with no stall, except the multi-cycle and Zfinx cases below.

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
- `uses_rs3` = 1 only for the four Zfinx fused multiply-adds; for every other instruction inst\[31:27\] is funct7 or immediate bits, not a register. With the 2-phase FMA (7.1) the rs3 term can only fire in phase 0, which stalls anyway, so it costs no extra cycle. It is kept so the rule stays correct if a third read port later makes FMA a 1-cycle instruction.

When `load_use` = 1:

1. Hold the PC and the IF/ID register.
2. Send a bubble to EX (`valid` = 0 in ID/EX).
3. On the next cycle the load is in MEM/WB and its data is forwarded to EX.

Penalty: 1 cycle, the same as CV32E40P.

### 8.2 All stall and flush conditions

| Condition | Action in ID | Cycles | CV32E40P |
| --- | --- | --- | --- |
| Load-use (8.1) | Stall, bubble to EX | 1 | 1 cycle, same rule |
| JALR uses a result from the previous instruction | No stall: JALR resolves in EX with forwarding | 0 | 1 cycle stall: CV32E40P takes jumps in ID |
| Divider busy (`ex_busy`) | Stall until EX is free | about 32 (divider design open) | 3 to 35 cycles for DIV/REM |
| Zfinx result not ready yet | Stall until the FPU writes back | depends on FPU latency | 1 to 19 cycles, set by `FPU_*_LAT` |
| Zfinx FMA rs3 read (7.1) | Phase 0: read rs3 into `rs3_hold`, stall, bubble to EX | 1 | 0 (third read port) |
| CSR read result | No stall: CSRs are read in EX and forwarded like an ALU result (8.5) | 0 | 1 cycle for most CSRs |
| CSR write to mstatus, frm or fcsr (`csr_serialize`) | Controller flushes IF and ID and refetches PC+4, so younger instructions are decoded with the new value (8.5) | 2 | 4 cycles for mstatus, mepc, mtvec, mcause, counters and others |
| `flush` (taken branch, jump, trap, MRET, FENCE.I) | Discard the instruction in ID, bubble to EX | 2-cycle branch penalty | Branch taken costs 3 cycles, jump 2 |

### 8.3 Priority

1. `flush` beats `stall`: a redirect from EX kills the instruction in ID even while it is stalled.
2. An instruction with `exc_valid` = 1 (illegal or fetch fault) never raises a load-use stall, because it reads no registers.
3. A bubble (`if_valid` = 0) never stalls.

### 8.4 Interrupt latency

Stalls add a few cycles, well inside the 100-cycle (1 µs) budget. The divider is the long case; it must be interruptible to keep the worst case low.

### 8.5 CSR access stage: EX

**Decision:** every CSR instruction reads and writes its CSR in one step in **EX**. The CSR file may physically sit next to WB, as the block diagram shows; what matters is the stage in which the access happens.

| Option | Dependent instruction after a CSR read | Back-to-back CSR instructions | Verdict |
| --- | --- | --- | --- |
| Read and write in EX | Result forwarded from EX/MEM like an ALU result: **0 stall** | Second one reads in EX after the first wrote in EX: correct with no extra logic | **Chosen** |
| Read and write in WB | Result exists only at WB: needs a CSR-use stall of up to 2 cycles, like load-use | Correct | Slower interrupt handlers (`csrr` followed by use is common) |
| Read in EX, write in WB | 0 stall | A CSR read in EX can miss a write still in MEM or WB: needs CSR forwarding or a stall | More logic for no gain |

The basis is CV32E40P: its User Manual (Pipeline Details, Table 12.1) gives CSR access as 1 cycle for most CSRs and 4 cycles for mstatus, mepc, mtvec, mcause, the counters and the debug CSRs.

**What ID does for a CSR instruction:**

1. Checks legality in ID: CSR exists, read-only write, privilege (section 9.1, checks 5 and 6). An illegal CSR instruction never reaches the CSR file.
2. Sends `csr_en`, `csr_op`, `csr_addr`, `csr_imm`, `csr_we` and `csr_re` to EX. `csr_we` and `csr_re` follow Table 7 of the Unprivileged ISA (Zicsr chapter): for example, CSRRS with rs1 = x0 does not write, and CSRRW with rd = x0 does not read.
3. Sets `csr_serialize` = 1 when `csr_we` = 1 and the address is one ID itself reads from: mstatus (0x300, for TW), frm (0x002) or fcsr (0x003). Without it, the instruction already in ID would be decoded with the old TW or frm value. The controller treats `csr_serialize` like FENCE.I: flush IF and ID and refetch from PC+4, a 2-cycle cost on these writes only. This is our narrower version of CV32E40P's 4-cycle mstatus access.

**Requirement on the CSR file and trap unit (outside ID):** a CSR write in EX must be suppressed when an older instruction in MEM or WB has an exception, so the exception stays precise.

## 9. Illegal-instruction detection

Any encoding not listed in section 4 is illegal. ID combines seven checks into one `illegal` signal, blocks all side effects of the instruction and sends it down the pipe as an exception with mcause = 2. CV32E40P follows the same policy: it "raises an illegal instruction exception for any instruction … explicitly defined as being illegal … as well as for any instruction that is left undefined".

### 9.1 The seven checks

| # | Check | Where | Illegal when |
| --- | --- | --- | --- |
| 1 | Unknown encoding | Decoder | No row of section 4 matches opcode, funct3, funct7 and fixed fields (for example rs2 = 0 for LR.W, FSQRT.S, FCVT) |
| 2 | Reserved compressed encoding | IF expander, carried as `illegal_c` | Any case marked illegal in section 4.8, including 0x0000 |
| 3 | Long instruction | Decoder | inst\[1:0\] = 11 and inst\[4:2\] = 111 (48-bit or longer); also 0xFFFFFFFF |
| 4 | Zfinx rounding mode | Decoder + `frm` | rm = 101 or 110; or rm = 111 while frm = 101, 110 or 111 |
| 5 | CSR access | Decoder + CSR address check | CSR does not exist; or `csr_we` = 1 on a read-only CSR (address bits \[11:10\] = 11) |
| 6 | CSR privilege | Decoder + `priv_m` | U mode accesses a CSR whose address bits \[9:8\] are not 00 |
| 7 | Privileged instruction | Decoder + `priv_m` + `mstatus_tw` | MRET in U mode; WFI in U mode with `mstatus_tw` = 1; SRET, URET, SFENCE.VMA, DRET always |

### 9.2 What ID does with an illegal instruction

1. Forces `reg_write`, `mem_read`, `mem_write`, `csr_we`, `branch`, `jal`, `jalr`, `md_en`, `fp_en` and `amo_en` to 0, so nothing changes state.
2. Forces `uses_rs1`, `uses_rs2` and `uses_rs3` to 0, so it causes no stall and never enters the 2-phase FMA sequence.
3. Sets `exc_valid` = 1, `exc_cause` = 2 and `exc_tval` = the original instruction bits (16 bits zero-extended for compressed code).
4. The trap unit takes the exception when the instruction reaches WB, after all older instructions have finished; younger ones are flushed.

If IF also reported `fetch_fault`, the fetch fault wins (`exc_cause` = 1) and the bits are not decoded, because they are not valid data.

### 9.3 Decoder coding rule

The decoder is a `unique case` (or a mask/match table) whose `default` branch sets `illegal` = 1. Anything not written into the table is illegal by construction. CV32E40P's decoder is written the same way: it clears all write enables and sets `illegal_insn_o` = 1 in every unmatched branch.

## 10. Decode control table

The decoder sets these control values for each group of instructions; everything not listed is 0. `reg_write` is shown before the rd = x0 rule clears it.

| Group | alu\_op | alu\_src\_a | alu\_src\_b | imm\_sel | uses rs1 / rs2 | reg\_write | wb\_sel | Other outputs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| LUI | PASS\_B | zero | imm | U | 0 / 0 | 1 | ALU |  |
| AUIPC | ADD | PC | imm | U | 0 / 0 | 1 | ALU |  |
| JAL | ADD (target) | PC | imm | J | 0 / 0 | 1 | PC link | jal |
| JALR | ADD (target) | rs1 | imm | I | 1 / 0 | 1 | PC link | jalr |
| Branches | from funct3 (compare) | rs1 | rs2 | B | 1 / 1 | 0 | none | branch, funct3 |
| Loads | ADD (address) | rs1 | imm | I | 1 / 0 | 1 | memory | mem\_read, funct3 |
| Stores | ADD (address) | rs1 | imm | S | 1 / 1 | 0 | none | mem\_write, funct3 |
| OP-IMM | from funct3 (+ funct7 for SRAI) | rs1 | imm | I | 1 / 0 | 1 | ALU |  |
| OP (R-type) | from funct3 + funct7 | rs1 | rs2 | none | 1 / 1 | 1 | ALU |  |
| M extension | none | rs1 | rs2 | none | 1 / 1 | 1 | ALU (MD result) | md\_en, md\_op = funct3 |
| A extension | ADD (address = rs1) | rs1 | zero | none | 1 / 1 (LR: 1 / 0) | 1 | memory | amo\_en, amo\_op, aq, rl |
| Zfinx | none | rs1 | rs2 | none | 1 / 1 (one-operand ops: 1 / 0); FMA also uses rs3 | 1 (FEQ, FLT, FLE, FCLASS, FCVT.W also write rd) | ALU (FPU result) | fp\_en, fp\_op, fp\_rm |
| CSR (register) | PASS\_A | rs1 | none | none | 1 / 0 | 1 | CSR | csr\_en, csr\_op, csr\_we, csr\_re |
| CSR (immediate) | PASS\_B | zero | imm | Z | 0 / 0 | 1 | CSR | csr\_en, csr\_op, csr\_imm, csr\_we, csr\_re |
| FENCE | none |  |  |  | 0 / 0 | 0 | none | fence |
| FENCE.I | none |  |  |  | 0 / 0 | 0 | none | fence\_i (flush) |
| ECALL, EBREAK, MRET, WFI | none |  |  |  | 0 / 0 | 0 | none | ecall / ebreak / mret / wfi |
| Illegal | none |  |  |  | 0 / 0 | 0 | none | exc\_valid, exc\_cause = 2 |

**Notes:**

- `PASS_A` is needed for CSR register forms, so `alu_op` has 12 values and is 4 bits wide.
- For JAL and JALR the ALU computes the jump target; WB writes `pc_link` (PC+2 or PC+4). CV32E40P does the opposite: its ALU computes PC+4 (`IMMB_PCINCR`) and a separate adder in ID computes the target.
- For branches, EX compares rs1 and rs2 and computes the target as PC + imm with its own adder.

### 10.1 Example decodes

| Instruction | Hex | alu\_op | src\_a | src\_b | imm | reg\_write | wb\_sel | mem |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| add x3, x1, x2 | 0x002081B3 | ADD | rs1 | rs2 | none | 1 | ALU | none |
| addi x3, x1, 5 | 0x00508193 | ADD | rs1 | imm | 5 | 1 | ALU | none |
| lw x5, 8(x6) | 0x00832283 | ADD | rs1 | imm | 8 | 1 | memory | read word |
| sw x5, 8(x6) | 0x00532423 | ADD | rs1 | imm | 8 | 0 | none | write word |
| beq x1, x2, +16 | 0x00208863 | compare EQ | rs1 | rs2 | 16 | 0 | none | none |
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
| Register file | 2 read, 1 write port | 3 read, 2 write ports | Smaller; FMA takes 1 extra cycle |
| x0 | Not stored, reads 0 | Not stored, reads 0 | Same |
| WB to ID same cycle | Bypass mux in the register file | Forwarding muxes in ID | Our forwarding is in EX, so ID only needs the WB bypass |
| Load-use | 1-cycle stall | 1-cycle stall | Same |
| JALR dependency | No stall | 1-cycle stall | Jumps resolve in EX |
| Illegal instructions | Default = illegal, mcause 2, mtval = bits | Default = illegal, mcause 2 | Same policy, plus U-mode checks |
| Controller | Separate block | Controller FSM inside ID | Keeps ID a pure decode block, easier to verify |

## 12. Verification checklist

- [ ] Every encoding in section 4 decodes legal; every other encoding decodes illegal (compare against a table generated from riscv-opcodes).
- [ ] All 65,536 16-bit encodings through the expander, compared against the Spike or Sail model.
- [ ] Assertion: `illegal` implies `reg_write`, `mem_read`, `mem_write` and `csr_we` are all 0.
- [ ] Assertion: a write to x0 never sets `reg_write`.
- [ ] Directed test: load followed by a dependent instruction stalls exactly 1 cycle.
- [ ] Directed test: WB write and ID read of the same register in one cycle returns the new value.
- [ ] Directed test: FMA whose rs3 is written by the instruction 1, 2 or 3 places before it (ALU result and load) gets the new rs3 value; covers the WB bypass, the `rs3_hold` WB snoop and EX forwarding on rs3.
- [ ] Directed test: FMA spends exactly 2 cycles in ID; a flush in either phase clears `fma_phase`.
- [ ] Directed test: WFI in U mode is illegal with `mstatus_tw` = 1 and legal with `mstatus_tw` = 0; WFI in M mode is always legal.
- [ ] Directed test: `csrw mstatus` (setting TW) followed by WFI in U mode, and `csrw frm` followed by an FP instruction with rm = 111, are decoded with the new CSR value.
- [ ] Directed test: `csrr x5, mscratch` followed by `addi x6, x5, 1` has no stall.
- [ ] riscv-arch-test suites for I, M, A, C, Zicsr, Zifencei and Zfinx pass.

## 13. Open issues

| # | Question | Proposed answer | Decide by |
| --- | --- | --- | --- |
| 1 | Zfinx: the deck includes it, but the spec working sheet says "later" | Keep it, as the deck says; drop sections 4.7 and 7.1 if it moves out | Review 02 |
| 2 | Third register read port for FMA | 2 ports + 1 extra cycle, with `fma_phase` and `rs3_hold` (7.1) | Review 02 |
| 3 | CSR access stage: the block diagram puts the CSR file in WB | Specified: read and write in EX, `csr_serialize` for mstatus, frm and fcsr (8.5). Needs agreement from the CSR and trap owners | Review 02 |
| 4 | Debug mode (DRET) | Illegal until debug is specified | When debug is specified |
| 5 | WFI in U mode | Specified: follow `mstatus_tw`, time limit 0 (4.4) | Review 02 |
| 6 | EX forwarding on rs3 for FMA | Needed by 7.1: a third forwarding comparator in EX. Needs agreement from the EX owner | Review 02 |

## 14. References

- [RISC-V Unprivileged ISA, 20250508](https://github.com/riscv/riscv-isa-manual/releases)
- [RISC-V Privileged Architecture](https://github.com/riscv/riscv-isa-manual/releases)
- [CV32E40P User Manual](https://github.com/openhwgroup/cv32e40p/tree/master/docs/source): Pipeline Details, Register File, Instruction Fetch, Exceptions and Interrupts, FPU
- [CV32E40P RTL](https://github.com/openhwgroup/cv32e40p/tree/master/rtl): `cv32e40p_id_stage.sv`, `cv32e40p_decoder.sv`, `cv32e40p_controller.sv`, `cv32e40p_register_file_ff.sv`, `cv32e40p_if_stage.sv`
- [riscv-opcodes](https://github.com/riscv/riscv-opcodes)
- Review 01: Core Specification deck, 12 Dec 2026
