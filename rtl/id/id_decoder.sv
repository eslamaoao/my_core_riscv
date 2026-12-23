// -----------------------------------------------------------------------------
// File   : id_decoder.sv
// Owner  : Eslam Ashraf
// Brief  : Instruction decoder: turns 32 instruction bits into control signals
// Spec   : ID stage specification, sections 4 and 10
// -----------------------------------------------------------------------------
// The decoder works in four steps, in the order of this file:
//
//   Step 1. Which group is it?       one row per instruction, 68 + 22 Zfinx
//   Step 2. Which ALU operation?     only for the ALU instructions
//   Step 3. What does it need?       one row per group (table of ID spec 10)
//   Step 4. Outputs of one group     branch, mem_read, csr_en and so on
//
// To add an instruction, add its row in step 1. If no group fits it, add a group
// in id_pkg.sv and its row in step 3.
//
// The decoder only looks at the instruction. Whether the instruction is allowed
// right now (privilege mode, CSR rules, rounding mode) is checked in
// id_exception.sv.
// -----------------------------------------------------------------------------

module id_decoder
  import core_pkg::*, id_pkg::*;
(
  input  logic [31:0] i_instr,         // 32-bit instruction, already expanded by IF
  input  logic [2:0]  i_frm,           // rounding mode in the frm CSR

  output ctrl_t       o_ctrl,          // control part of the ID/EX record
  output imm_sel_e    o_imm_sel,       // immediate format to build
  output logic        o_uses_rs1,      // the instruction reads rs1
  output logic        o_uses_rs2,      // the instruction reads rs2
  output logic        o_uses_rs3,      // the instruction reads rs3
  output logic        o_uses_rm,       // the instruction has a rounding-mode field
  output logic        o_unknown        // no instruction has this encoding
);

// Instruction fields. They are in the same place in every format (ID spec 4.0).
logic [2:0]  funct3;
logic [4:0]  rd;
logic [4:0]  rs1;
logic [11:0] csr_addr;

assign funct3   = i_instr[14:12];
assign rd       = i_instr[11:7];
assign rs1      = i_instr[19:15];
assign csr_addr = i_instr[31:20];

group_e    group;                      // result of step 1
alu_op_e   alu_op;                     // result of step 2
ctrl_row_t row;                        // result of step 3
fp_row_t   fp;                         // row of the Zfinx table

logic      is_lr;                      // LR.W, the only atomic that does not read rs2
logic      csr_is_write;               // CSRRW or CSRRWI
logic      csr_we;
logic      csr_re;

// -----------------------------------------------------------------------------
// Step 1. Which group is it? One row per instruction (ID spec 4)
// -----------------------------------------------------------------------------
// '?' means any value. An encoding without a row is illegal.

id_fp_decoder u_fp_decoder
(
  .i_instr (i_instr),
  .o_row   (fp)
);

always_comb
 begin
  //    funct7   rs2   rs1  f3   rd   opcode
  unique casez (i_instr)

   // Upper immediate and jumps
   32'b???????_?????_?????_???_?????_0110111 : group = GRP_LUI;        // LUI
   32'b???????_?????_?????_???_?????_0010111 : group = GRP_AUIPC;      // AUIPC
   32'b???????_?????_?????_???_?????_1101111 : group = GRP_JAL;        // JAL
   32'b???????_?????_?????_000_?????_1100111 : group = GRP_JALR;       // JALR

   // Branches
   32'b???????_?????_?????_000_?????_1100011 : group = GRP_BRANCH;     // BEQ
   32'b???????_?????_?????_001_?????_1100011 : group = GRP_BRANCH;     // BNE
   32'b???????_?????_?????_100_?????_1100011 : group = GRP_BRANCH;     // BLT
   32'b???????_?????_?????_101_?????_1100011 : group = GRP_BRANCH;     // BGE
   32'b???????_?????_?????_110_?????_1100011 : group = GRP_BRANCH;     // BLTU
   32'b???????_?????_?????_111_?????_1100011 : group = GRP_BRANCH;     // BGEU

   // Loads
   32'b???????_?????_?????_000_?????_0000011 : group = GRP_LOAD;       // LB
   32'b???????_?????_?????_001_?????_0000011 : group = GRP_LOAD;       // LH
   32'b???????_?????_?????_010_?????_0000011 : group = GRP_LOAD;       // LW
   32'b???????_?????_?????_100_?????_0000011 : group = GRP_LOAD;       // LBU
   32'b???????_?????_?????_101_?????_0000011 : group = GRP_LOAD;       // LHU

   // Stores
   32'b???????_?????_?????_000_?????_0100011 : group = GRP_STORE;      // SB
   32'b???????_?????_?????_001_?????_0100011 : group = GRP_STORE;      // SH
   32'b???????_?????_?????_010_?????_0100011 : group = GRP_STORE;      // SW

   // ALU with an immediate. Only the shifts have a funct7.
   32'b???????_?????_?????_000_?????_0010011 : group = GRP_OP_IMM;     // ADDI
   32'b???????_?????_?????_010_?????_0010011 : group = GRP_OP_IMM;     // SLTI
   32'b???????_?????_?????_011_?????_0010011 : group = GRP_OP_IMM;     // SLTIU
   32'b???????_?????_?????_100_?????_0010011 : group = GRP_OP_IMM;     // XORI
   32'b???????_?????_?????_110_?????_0010011 : group = GRP_OP_IMM;     // ORI
   32'b???????_?????_?????_111_?????_0010011 : group = GRP_OP_IMM;     // ANDI
   32'b0000000_?????_?????_001_?????_0010011 : group = GRP_OP_IMM;     // SLLI
   32'b0000000_?????_?????_101_?????_0010011 : group = GRP_OP_IMM;     // SRLI
   32'b0100000_?????_?????_101_?????_0010011 : group = GRP_OP_IMM;     // SRAI

   // ALU with two registers
   32'b0000000_?????_?????_000_?????_0110011 : group = GRP_OP;         // ADD
   32'b0100000_?????_?????_000_?????_0110011 : group = GRP_OP;         // SUB
   32'b0000000_?????_?????_001_?????_0110011 : group = GRP_OP;         // SLL
   32'b0000000_?????_?????_010_?????_0110011 : group = GRP_OP;         // SLT
   32'b0000000_?????_?????_011_?????_0110011 : group = GRP_OP;         // SLTU
   32'b0000000_?????_?????_100_?????_0110011 : group = GRP_OP;         // XOR
   32'b0000000_?????_?????_101_?????_0110011 : group = GRP_OP;         // SRL
   32'b0100000_?????_?????_101_?????_0110011 : group = GRP_OP;         // SRA
   32'b0000000_?????_?????_110_?????_0110011 : group = GRP_OP;         // OR
   32'b0000000_?????_?????_111_?????_0110011 : group = GRP_OP;         // AND

   // M extension
   32'b0000001_?????_?????_000_?????_0110011 : group = GRP_MULDIV;     // MUL
   32'b0000001_?????_?????_001_?????_0110011 : group = GRP_MULDIV;     // MULH
   32'b0000001_?????_?????_010_?????_0110011 : group = GRP_MULDIV;     // MULHSU
   32'b0000001_?????_?????_011_?????_0110011 : group = GRP_MULDIV;     // MULHU
   32'b0000001_?????_?????_100_?????_0110011 : group = GRP_MULDIV;     // DIV
   32'b0000001_?????_?????_101_?????_0110011 : group = GRP_MULDIV;     // DIVU
   32'b0000001_?????_?????_110_?????_0110011 : group = GRP_MULDIV;     // REM
   32'b0000001_?????_?????_111_?????_0110011 : group = GRP_MULDIV;     // REMU

   // A extension. The last two bits of funct7 are aq and rl.
   32'b00010??_00000_?????_010_?????_0101111 : group = GRP_AMO;        // LR.W
   32'b00011??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // SC.W
   32'b00001??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOSWAP.W
   32'b00000??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOADD.W
   32'b00100??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOXOR.W
   32'b01100??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOAND.W
   32'b01000??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOOR.W
   32'b10000??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOMIN.W
   32'b10100??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOMAX.W
   32'b11000??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOMINU.W
   32'b11100??_?????_?????_010_?????_0101111 : group = GRP_AMO;        // AMOMAXU.W

   // CSR. The address is in the funct7 and rs2 fields.
   32'b???????_?????_?????_001_?????_1110011 : group = GRP_CSR_REG;    // CSRRW
   32'b???????_?????_?????_010_?????_1110011 : group = GRP_CSR_REG;    // CSRRS
   32'b???????_?????_?????_011_?????_1110011 : group = GRP_CSR_REG;    // CSRRC
   32'b???????_?????_?????_101_?????_1110011 : group = GRP_CSR_IMM;    // CSRRWI
   32'b???????_?????_?????_110_?????_1110011 : group = GRP_CSR_IMM;    // CSRRSI
   32'b???????_?????_?????_111_?????_1110011 : group = GRP_CSR_IMM;    // CSRRCI

   // Memory ordering. The other fields are ignored.
   32'b???????_?????_?????_000_?????_0001111 : group = GRP_FENCE;      // FENCE
   32'b???????_?????_?????_001_?????_0001111 : group = GRP_FENCE_I;    // FENCE.I

   // System. All 32 bits are fixed.
   32'b0000000_00000_00000_000_00000_1110011 : group = GRP_ECALL;      // ECALL
   32'b0000000_00001_00000_000_00000_1110011 : group = GRP_EBREAK;     // EBREAK
   32'b0011000_00010_00000_000_00000_1110011 : group = GRP_MRET;       // MRET
   32'b0001000_00101_00000_000_00000_1110011 : group = GRP_WFI;        // WFI

   // Not in this table: it is one of the 22 Zfinx instructions, or illegal
   default : group = fp.known ? GRP_FP : GRP_ILLEGAL;
  endcase
 end

assign o_unknown = (group == GRP_ILLEGAL);

// -----------------------------------------------------------------------------
// Step 2. Which ALU operation? (groups OP and OP-IMM only)
// -----------------------------------------------------------------------------
// funct3 picks the operation. inst[30] separates SUB from ADD and SRA from SRL.
// There is no SUBI: in ADDI, inst[30] belongs to the immediate.

always_comb
 begin
  unique case (funct3)
   3'b000  : alu_op = ((group == GRP_OP) && i_instr[30]) ? ALU_SUB : ALU_ADD;
   3'b001  : alu_op = ALU_SLL;
   3'b010  : alu_op = ALU_SLT;
   3'b011  : alu_op = ALU_SLTU;
   3'b100  : alu_op = ALU_XOR;
   3'b101  : alu_op = i_instr[30] ? ALU_SRA : ALU_SRL;
   3'b110  : alu_op = ALU_OR;
   default : alu_op = ALU_AND;         // 3'b111
  endcase
 end

// -----------------------------------------------------------------------------
// Step 3. What does the group need? One row per group (ID spec 10)
// -----------------------------------------------------------------------------

assign is_lr = (i_instr[31:27] == AMO_LR);

always_comb
 begin
  //                    ALU         ALU         ALU        immediate reads reads        writes value
  //                    operation   input A     input B    format    rs1   rs2          rd     for rd
  unique case (group)
   GRP_LUI     : row = '{ALU_PASS_B, SRC_A_ZERO, SRC_B_IMM, IMM_U,    1'b0, 1'b0,        1'b1, WB_SEL_ALU    };
   GRP_AUIPC   : row = '{ALU_ADD,    SRC_A_PC,   SRC_B_IMM, IMM_U,    1'b0, 1'b0,        1'b1, WB_SEL_ALU    };
   GRP_JAL     : row = '{ALU_NONE,   SRC_A_PC,   SRC_B_IMM, IMM_J,    1'b0, 1'b0,        1'b1, WB_SEL_PC_LINK};
   GRP_JALR    : row = '{ALU_NONE,   SRC_A_RS1,  SRC_B_IMM, IMM_I,    1'b1, 1'b0,        1'b1, WB_SEL_PC_LINK};
   GRP_BRANCH  : row = '{ALU_NONE,   SRC_A_RS1,  SRC_B_RS2, IMM_B,    1'b1, 1'b1,        1'b0, WB_SEL_NONE   };
   GRP_LOAD    : row = '{ALU_ADD,    SRC_A_RS1,  SRC_B_IMM, IMM_I,    1'b1, 1'b0,        1'b1, WB_SEL_MEM    };
   GRP_STORE   : row = '{ALU_ADD,    SRC_A_RS1,  SRC_B_IMM, IMM_S,    1'b1, 1'b1,        1'b0, WB_SEL_NONE   };
   GRP_OP_IMM  : row = '{alu_op,     SRC_A_RS1,  SRC_B_IMM, IMM_I,    1'b1, 1'b0,        1'b1, WB_SEL_ALU    };
   GRP_OP      : row = '{alu_op,     SRC_A_RS1,  SRC_B_RS2, IMM_NONE, 1'b1, 1'b1,        1'b1, WB_SEL_ALU    };
   GRP_MULDIV  : row = '{ALU_NONE,   SRC_A_RS1,  SRC_B_RS2, IMM_NONE, 1'b1, 1'b1,        1'b1, WB_SEL_ALU    };
   GRP_AMO     : row = '{ALU_ADD,    SRC_A_RS1,  SRC_B_IMM, IMM_NONE, 1'b1, !is_lr,      1'b1, WB_SEL_MEM    };
   GRP_FP      : row = '{ALU_NONE,   SRC_A_RS1,  SRC_B_RS2, IMM_NONE, 1'b1, fp.uses_rs2, 1'b1, WB_SEL_ALU    };
   GRP_CSR_REG : row = '{ALU_PASS_A, SRC_A_RS1,  SRC_B_RS2, IMM_NONE, 1'b1, 1'b0,        1'b1, WB_SEL_CSR    };
   GRP_CSR_IMM : row = '{ALU_PASS_B, SRC_A_ZERO, SRC_B_IMM, IMM_Z,    1'b0, 1'b0,        1'b1, WB_SEL_CSR    };

   // FENCE, FENCE.I, ECALL, EBREAK, MRET, WFI and illegal need nothing here
   default     : row = '{ALU_NONE,   SRC_A_RS1,  SRC_B_RS2, IMM_NONE, 1'b0, 1'b0,        1'b0, WB_SEL_NONE   };
  endcase
 end

assign o_imm_sel  = row.imm_sel;
assign o_uses_rs1 = row.uses_rs1;
assign o_uses_rs2 = row.uses_rs2;
assign o_uses_rs3 = fp.uses_rs3;       // only the fused multiply-adds
assign o_uses_rm  = fp.uses_rm;

// -----------------------------------------------------------------------------
// Step 4. Outputs that belong to one group ("Other outputs" in ID spec 10)
// -----------------------------------------------------------------------------

// Is the CSR really written, and really read? (ID spec 4.3)
// CSRRW and CSRRWI always write; the others write only if the rs1 field is not 0.
// CSRRW and CSRRWI read only if rd is not x0; the others always read.
assign csr_is_write = (funct3[1:0] == CSR_OP_WRITE);
assign csr_we       =  csr_is_write || (rs1 != 5'd0);
assign csr_re       = !csr_is_write || (rd  != 5'd0);

always_comb
 begin
  // Everything starts at 0. A group turns on only what is written for it.
  o_ctrl           = CTRL_NONE;

  // From the control table. x0 is never written (ID spec 7.2).
  o_ctrl.alu_op    = row.alu_op;
  o_ctrl.alu_src_a = row.alu_src_a;
  o_ctrl.alu_src_b = row.alu_src_b;
  o_ctrl.wb_sel    = row.wb_sel;
  o_ctrl.reg_write = row.reg_write && (rd != 5'd0);

  unique case (group)
   GRP_BRANCH  : o_ctrl.branch    = 1'b1;
   GRP_JAL     : o_ctrl.jal       = 1'b1;
   GRP_JALR    : o_ctrl.jalr      = 1'b1;
   GRP_LOAD    : o_ctrl.mem_read  = 1'b1;
   GRP_STORE   : o_ctrl.mem_write = 1'b1;

   GRP_MULDIV  :
    begin
     o_ctrl.md_en      = 1'b1;
     o_ctrl.md_op      = md_op_e'(funct3);
    end

   GRP_AMO     :
    begin
     o_ctrl.amo_en     = 1'b1;
     o_ctrl.amo_op     = amo_op_e'(i_instr[31:27]);
     o_ctrl.amo_aq     = i_instr[26];
     o_ctrl.amo_rl     = i_instr[25];
    end

   GRP_FP      :
    begin
     o_ctrl.fp_en      = 1'b1;
     o_ctrl.fp_op      = fp.fp_op;
     if (fp.uses_rm)                   // "dynamic" means: use the frm CSR
      begin
       o_ctrl.fp_rm    = (funct3 == RM_DYN) ? fp_rm_e'(i_frm) : fp_rm_e'(funct3);
      end
    end

   GRP_CSR_REG,
   GRP_CSR_IMM :
    begin
     o_ctrl.csr_en     = 1'b1;
     o_ctrl.csr_op     = csr_op_e'(funct3[1:0]);
     o_ctrl.csr_imm    = (group == GRP_CSR_IMM);
     o_ctrl.csr_status = csr_is_status(csr_addr, csr_we);
     o_ctrl.csr_addr   = csr_addr;
     o_ctrl.csr_we     = csr_we;
     o_ctrl.csr_re     = csr_re;
    end

   GRP_FENCE   : o_ctrl.fence     = 1'b1;
   GRP_FENCE_I : o_ctrl.fence_i   = 1'b1;
   GRP_ECALL   : o_ctrl.ecall     = 1'b1;
   GRP_EBREAK  : o_ctrl.ebreak    = 1'b1;
   GRP_MRET    : o_ctrl.mret      = 1'b1;
   GRP_WFI     : o_ctrl.wfi       = 1'b1;

   default     : ;                     // LUI, AUIPC, OP, OP-IMM: step 3 said it all
  endcase
 end

endmodule
