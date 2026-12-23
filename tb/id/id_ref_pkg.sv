// -----------------------------------------------------------------------------
// File   : id_ref_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Reference model: what ID must say about one instruction
// Spec   : ID stage specification, sections 4, 5, 8.5, 9 and 10
// -----------------------------------------------------------------------------
// Test code only. The golden model is the HTML explorers (tb_id_golden.sv). This
// package is a second opinion that is fast enough for millions of instructions.
// It is written in a different way than the RTL on purpose, so the same mistake is
// not made twice:
//
//   RTL                              this file
//   ---------------------------      ------------------------------------------
//   looks at the encoding            looks at the name of the instruction
//   goes group by group              goes field by field
//   own instruction table            official table (riscv_opcodes_pkg.sv)
//   immediate from bit positions     immediate from additions
//   CSR names of core_pkg.sv         CSR addresses as numbers
// -----------------------------------------------------------------------------

package id_ref_pkg;

import core_pkg::*;
import riscv_opcodes_pkg::*;

// What ID reads from the CSR file
typedef struct
{
  logic       user_mode;
  logic       tw;                      // mstatus.TW
  logic [2:0] frm;
  logic [2:0] mcounteren;
} csr_state_t;

// What ID must answer
typedef struct
{
  int          row;                    // row in OPCODES, -1 = no such instruction
  ctrl_t       ctrl;
  exc_t        exc;
  logic [31:0] imm;
  logic        rs1;                    // reads rs1
  logic        rs2;
  logic        rs3;
} answer_t;

// -----------------------------------------------------------------------------
// Tables, filled in once by ref_init
// -----------------------------------------------------------------------------

ctrl_t row_ctrl       [NUM_INSTR];     // control values that never change, per instruction
int    rows_of_opcode [128][$];        // to find an instruction quickly
bit    csr_there      [4096];          // the core has this CSR (WB spec 2.1)
bit    csr_status_any [4096];          // status CSR when read or written (8.5)

function automatic void ref_init ();
 int there  [] = '{'h001, 'h002, 'h003,                                       // fflags, frm, fcsr
                   'hC00, 'hC02, 'hC80, 'hC82,                                // cycle(h), instret(h)
                   'hF11, 'hF12, 'hF13, 'hF14,                                // vendor, arch, imp, hart ID
                   'h300, 'h301, 'h304, 'h305, 'h306, 'h307, 'h320,           // mstatus, misa, mie, mtvec, mcounteren, mtvt, mcountinhibit
                   'h340, 'h341, 'h342, 'h343, 'h344, 'h345, 'h347, 'hFB1,    // mscratch, mepc, mcause, mtval, mip, mnxti, mintthresh, mintstatus
                   'h3A0, 'h3A1,                                              // pmpcfg0-1
                   'h3B0, 'h3B1, 'h3B2, 'h3B3, 'h3B4, 'h3B5, 'h3B6, 'h3B7,    // pmpaddr0-7
                   'hB00, 'hB02, 'hB80, 'hB82};                               // mcycle(h), minstret(h)
 int status [] = '{'h300, 'h306, 'h341, 'h305, 'h342, 'h345, 'h320,           // mstatus, mcounteren, mepc, mtvec, mcause, mnxti, mcountinhibit
                   'hB00, 'hB02, 'hB80, 'hB82, 'hC00, 'hC02, 'hC80, 'hC82};   // counters
 opcode_t official;

 foreach (there[i])  csr_there[there[i]]       = 1;
 foreach (status[i]) csr_status_any[status[i]] = 1;

 for (int i = 0; i < NUM_INSTR; i++)
  begin
   official    = OPCODES[i];
   row_ctrl[i] = ctrl_of(official);
   rows_of_opcode[official.match[6:0]].push_back(i);
  end
endfunction

// -----------------------------------------------------------------------------
// Control values that depend only on which instruction it is (ID spec 3.4, 10)
// -----------------------------------------------------------------------------

function automatic ctrl_t ctrl_of (input opcode_t op);
 ctrl_t c = '0;

 // ALU operation
 case (op.name)
  "sub"                                   : c.alu_op = ALU_SUB;
  "sll",  "slli"                          : c.alu_op = ALU_SLL;
  "slt",  "slti"                          : c.alu_op = ALU_SLT;
  "sltu", "sltiu"                         : c.alu_op = ALU_SLTU;
  "xor",  "xori"                          : c.alu_op = ALU_XOR;
  "srl",  "srli"                          : c.alu_op = ALU_SRL;
  "sra",  "srai"                          : c.alu_op = ALU_SRA;
  "or",   "ori"                           : c.alu_op = ALU_OR;
  "and",  "andi"                          : c.alu_op = ALU_AND;
  "csrrw", "csrrs", "csrrc"               : c.alu_op = ALU_PASS_A;
  "lui", "csrrwi", "csrrsi", "csrrci"     : c.alu_op = ALU_PASS_B;
  default                                 : c.alu_op = ALU_ADD;       // also "none"
 endcase

 // ALU input A
 case (op.name)
  "auipc", "jal"                          : c.alu_src_a = SRC_A_PC;
  "lui", "csrrwi", "csrrsi", "csrrci"     : c.alu_src_a = SRC_A_ZERO;
  default                                 : c.alu_src_a = SRC_A_RS1;
 endcase

 // ALU input B: the immediate, if there is one. Branches compare rs1 with rs2,
 // and atomics add an immediate of 0.
 case (op.imm)
  "I", "S", "U", "J", "Z"                 : c.alu_src_b = SRC_B_IMM;
  default                                 : c.alu_src_b = SRC_B_RS2;
 endcase

 // Value written to rd
 c.reg_write = op.rd;
 case (op.name)
  "jal", "jalr"                           : c.wb_sel = WB_SEL_PC_LINK;
  "lb", "lh", "lw", "lbu", "lhu"          : c.wb_sel = WB_SEL_MEM;
  default                                 : c.wb_sel = WB_SEL_ALU;    // also "none"
 endcase

 // What kind of instruction it is
 case (op.name)
  "beq", "bne", "blt", "bge",
  "bltu", "bgeu"                          : c.branch    = 1;
  "jal"                                   : c.jal       = 1;
  "jalr"                                  : c.jalr      = 1;
  "lb", "lh", "lw", "lbu", "lhu"          : c.mem_read  = 1;
  "sb", "sh", "sw"                        : c.mem_write = 1;
  "mul", "mulh", "mulhsu", "mulhu",
  "div", "divu", "rem", "remu"            : c.md_en     = 1;
  "fence"                                 : c.fence     = 1;
  "fence.i"                               : c.fence_i   = 1;
  "ecall"                                 : c.ecall     = 1;
  "ebreak"                                : c.ebreak    = 1;
  "mret"                                  : c.mret      = 1;
  "wfi"                                   : c.wfi       = 1;
  default                                 : ;
 endcase

 // Atomics
 case (op.name)
  "lr.w", "sc.w", "amoswap.w", "amoadd.w", "amoxor.w", "amoand.w",
  "amoor.w", "amomin.w", "amomax.w", "amominu.w", "amomaxu.w" :
   begin
    c.amo_en    = 1;
    c.alu_src_b = SRC_B_IMM;
    c.wb_sel    = WB_SEL_MEM;
   end
  default : ;
 endcase

 // CSR instructions
 case (op.name)
  "csrrw", "csrrs", "csrrc", "csrrwi", "csrrsi", "csrrci" :
   begin
    c.csr_en    = 1;
    c.wb_sel    = WB_SEL_CSR;
    c.csr_imm   = (op.imm == "Z");
   end
  default : ;
 endcase

 // Zfinx
 c.fp_en = 1;
 case (op.name)
  "fadd.s"    : c.fp_op = FP_ADD;
  "fsub.s"    : c.fp_op = FP_SUB;
  "fmul.s"    : c.fp_op = FP_MUL;
  "fdiv.s"    : c.fp_op = FP_DIV;
  "fsqrt.s"   : c.fp_op = FP_SQRT;
  "fsgnj.s"   : c.fp_op = FP_SGNJ;
  "fsgnjn.s"  : c.fp_op = FP_SGNJN;
  "fsgnjx.s"  : c.fp_op = FP_SGNJX;
  "fmin.s"    : c.fp_op = FP_MIN;
  "fmax.s"    : c.fp_op = FP_MAX;
  "fcvt.w.s"  : c.fp_op = FP_CVT_W_S;
  "fcvt.wu.s" : c.fp_op = FP_CVT_WU_S;
  "fcvt.s.w"  : c.fp_op = FP_CVT_S_W;
  "fcvt.s.wu" : c.fp_op = FP_CVT_S_WU;
  "feq.s"     : c.fp_op = FP_EQ;
  "flt.s"     : c.fp_op = FP_LT;
  "fle.s"     : c.fp_op = FP_LE;
  "fclass.s"  : c.fp_op = FP_CLASS;
  "fmadd.s"   : c.fp_op = FP_MADD;
  "fmsub.s"   : c.fp_op = FP_MSUB;
  "fnmsub.s"  : c.fp_op = FP_NMSUB;
  "fnmadd.s"  : c.fp_op = FP_NMADD;
  default     : c.fp_en = 0;
 endcase

 return c;
endfunction

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

// The row of the official table, or -1 when no instruction has this encoding
function automatic int find_row (input logic [31:0] instr);
 int opcode = instr[6:0];
 int row;
 opcode_t official;
 for (int i = 0; i < rows_of_opcode[opcode].size(); i++)
  begin
   row      = rows_of_opcode[opcode][i];
   official = OPCODES[row];
   if ((instr & official.mask) == official.match) return row;
  end
 return -1;
endfunction

// The instruction of one row. Its free bits (registers, immediate) come from "free".
function automatic logic [31:0] instr_of_row (input int row, input logic [31:0] free);
 opcode_t official = OPCODES[row];
 return (free & ~official.mask) | official.match;
endfunction

// Builds an instruction from its name: op("add", .rd(3), .rs1(1), .rs2(2))
function automatic logic [31:0] op (input name_t name, input int rd  = 0, input int rs1 = 0,
                                    input int rs2 = 0, input int rs3 = 0, input int imm = 0,
                                    input int rm  = 0);
 opcode_t official;
 for (int i = 0; i < NUM_INSTR; i++)
  begin
   official = OPCODES[i];
   if (official.name == name)
     return official.match | (rd << 7) | (rs1 << 15) | (rs2 << 20) | (rs3 << 27) | (imm << 20) | (rm << 12);
  end
 $fatal(1, "op: there is no instruction %0s", name);
endfunction

// Name of an instruction, for messages
function automatic name_t name_of (input logic [31:0] instr);
 int      row = find_row(instr);
 opcode_t official;
 if (row < 0) return "unknown";
 official = OPCODES[row];
 return official.name;
endfunction

function automatic logic [31:0] immediate (input logic [31:0] instr, input logic [7:0] fmt);
 int neg = instr[31] ? 1 : 0;
 case (fmt)
  "I"     : return 32'(instr[30:20]) - neg * 2048;
  "S"     : return 32'(instr[30:25]) * 32 + 32'(instr[11:7]) - neg * 2048;
  "B"     : return 32'(instr[7]) * 2048 + 32'(instr[30:25]) * 32 + 32'(instr[11:8]) * 2 - neg * 4096;
  "U"     : return 32'(instr[31:12]) * 4096;
  "J"     : return 32'(instr[19:12]) * 4096 + 32'(instr[20]) * 2048 + 32'(instr[30:21]) * 2 - neg * 1048576;
  "Z"     : return 32'(instr[19:15]);
  default : return 0;
 endcase
endfunction

// The CSR rules of ID spec 9.1, checks 5 and 6
function automatic logic csr_allowed (input logic [11:0] addr, input logic write, input csr_state_t csr);
 if (!csr_there[addr])                                            return 0;
 if (write && addr >= 12'hC00)                                    return 0;   // read-only
 if (csr.user_mode && addr[9:8] != 0)                             return 0;   // machine mode only
 if (csr.user_mode && addr inside {12'hC00, 12'hC80})             return csr.mcounteren[0];
 if (csr.user_mode && addr inside {12'hC02, 12'hC82})             return csr.mcounteren[2];
 return 1;
endfunction

// -----------------------------------------------------------------------------
// The complete answer of ID for one instruction
// -----------------------------------------------------------------------------

function automatic answer_t ref_answer (input if_id_t d, input csr_state_t csr);
 answer_t     a;
 opcode_t     op;
 logic        legal;
 logic        is_csrrw;
 logic [2:0]  rm;
 logic [31:0] instr = d.instr;

 a.row  = find_row(instr);
 a.ctrl = '0;
 a.exc  = '0;
 a.imm  = 0;
 {a.rs3, a.rs2, a.rs1} = 3'b000;
 legal  = (a.row >= 0) && !d.illegal_c;

 if (a.row >= 0)
  begin
   op     = OPCODES[a.row];
   a.ctrl = row_ctrl[a.row];
   a.imm  = immediate(instr, op.imm);
   a.rs1  = op.rs1;
   a.rs2  = op.rs2;
   a.rs3  = op.rs3;

   if (instr[11:7] == 0) a.ctrl.reg_write = 0;                   // x0 is never written

   if (a.ctrl.md_en) a.ctrl.md_op = md_op_e'(instr[14:12]);

   if (a.ctrl.amo_en)
    begin
     a.ctrl.amo_op = amo_op_e'(instr[31:27]);
     a.ctrl.amo_aq = instr[26];
     a.ctrl.amo_rl = instr[25];
    end

   if (op.rm)
    begin
     rm           = (instr[14:12] == 7) ? csr.frm : instr[14:12];
     a.ctrl.fp_rm = fp_rm_e'(rm);
     if (rm >= 5) legal = 0;
    end

   if (a.ctrl.csr_en)
    begin
     a.ctrl.csr_op     = csr_op_e'(instr[13:12]);
     a.ctrl.csr_addr   = instr[31:20];
     is_csrrw          = (op.name == "csrrw") || (op.name == "csrrwi");
     a.ctrl.csr_we     =  is_csrrw || (instr[19:15] != 0);
     a.ctrl.csr_re     = !is_csrrw || (instr[11:7]  != 0);
     a.ctrl.csr_status = csr_status_any[instr[31:20]] ||
                         (a.ctrl.csr_we && instr[31:20] inside {12'h002, 12'h003});
     if (!csr_allowed(instr[31:20], a.ctrl.csr_we, csr)) legal = 0;
    end

   if (csr.user_mode && a.ctrl.mret)          legal = 0;
   if (csr.user_mode && a.ctrl.wfi && csr.tw) legal = 0;
  end

 // The reason to trap. A failed fetch wins over everything else.
 if (d.fetch_fault)
  begin
   a.exc = '{valid: 1, cause: EXC_INSTR_ACCESS_FAULT, tval: d.fault_addr, vec: d.fault_vec};
  end
 else if (!legal)
  begin
   a.exc.valid = 1;
   a.exc.cause = EXC_ILLEGAL_INSTR;
   a.exc.tval  = d.is_compressed ? (d.instr_orig & 32'h0000FFFF) : d.instr_orig;
  end

 // An instruction that traps does nothing and reads nothing
 if (a.exc.valid)
  begin
   a.ctrl = '0;
   a.imm  = 0;
   {a.rs3, a.rs2, a.rs1} = 3'b000;
  end

 return a;
endfunction

endpackage
