// -----------------------------------------------------------------------------
// File   : id_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Types and functions used only inside the ID stage
// Spec   : ID stage specification, sections 5, 7.4, 8.5, 9.1 and 10
// -----------------------------------------------------------------------------
// Nothing here leaves the stage. What other stages also need is in core_pkg.sv.
//
// Contents
//   1. Instruction groups
//   2. Immediate formats
//   3. Rows of the two decoder tables
//   4. Forwarding source
//   5. CSR rules
// -----------------------------------------------------------------------------

package id_pkg;

import core_pkg::*;

// =============================================================================
// 1. Instruction groups
// =============================================================================
// All instructions of a group need the same control values, so the decoder finds
// the group first. The groups are the rows of the control table (ID spec 10).

typedef enum logic [4:0]
{
  GRP_ILLEGAL,                       // no instruction has this encoding
  GRP_LUI,
  GRP_AUIPC,
  GRP_JAL,
  GRP_JALR,
  GRP_BRANCH,                        // BEQ, BNE, BLT, BGE, BLTU, BGEU
  GRP_LOAD,                          // LB, LH, LW, LBU, LHU
  GRP_STORE,                         // SB, SH, SW
  GRP_OP_IMM,                        // ALU operation on rs1 and the immediate
  GRP_OP,                            // ALU operation on rs1 and rs2
  GRP_MULDIV,                        // M extension
  GRP_AMO,                           // A extension
  GRP_FP,                            // Zfinx
  GRP_CSR_REG,                       // CSRRW, CSRRS, CSRRC
  GRP_CSR_IMM,                       // CSRRWI, CSRRSI, CSRRCI
  GRP_FENCE,
  GRP_FENCE_I,
  GRP_ECALL,
  GRP_EBREAK,
  GRP_MRET,
  GRP_WFI
} group_e;

// =============================================================================
// 2. Immediate formats
// =============================================================================

typedef enum logic [2:0]
{
  IMM_I    = 3'b000,                 // OP-IMM, loads, JALR
  IMM_S    = 3'b001,                 // stores
  IMM_B    = 3'b010,                 // branches
  IMM_U    = 3'b011,                 // LUI, AUIPC
  IMM_J    = 3'b100,                 // JAL
  IMM_Z    = 3'b101,                 // CSR instructions with an immediate
  IMM_NONE = 3'b111                  // no immediate: ID sends 0
} imm_sel_e;

// =============================================================================
// 3. Rows of the two decoder tables
// =============================================================================

// One row of the control table in id_decoder.sv
typedef struct packed
{
  alu_op_e     alu_op;
  alu_src_a_e  alu_src_a;
  alu_src_b_e  alu_src_b;
  imm_sel_e    imm_sel;
  logic        uses_rs1;
  logic        uses_rs2;
  logic        reg_write;
  wb_sel_e     wb_sel;
} ctrl_row_t;

// One row of the Zfinx table in id_fp_decoder.sv
typedef struct packed
{
  logic        known;                // the encoding exists
  fp_op_e      fp_op;
  logic        uses_rs2;
  logic        uses_rs3;
  logic        uses_rm;              // funct3 is a rounding mode
} fp_row_t;

// "none" in the control table: ID sends 0 and EX ignores the field (ID spec 3.4)
localparam alu_op_e ALU_NONE    = ALU_ADD;
localparam wb_sel_e WB_SEL_NONE = WB_SEL_ALU;

// =============================================================================
// 4. Forwarding source
// =============================================================================
// The result of one older instruction that is still in the pipeline.

typedef struct packed
{
  logic        we;                   // it writes rd, and the value is ready
  logic [4:0]  rd;                   // register it writes
  logic [31:0] data;                 // value it writes
} fwd_src_t;

// =============================================================================
// 5. CSR rules
// =============================================================================

// 1 = this core has the CSR (list: WB spec 2.1)
function automatic logic csr_exists (input logic [11:0] addr);
 case (addr)
  CSR_FFLAGS,     CSR_FRM,       CSR_FCSR,
  CSR_CYCLE,      CSR_CYCLEH,    CSR_INSTRET,    CSR_INSTRETH,
  CSR_MVENDORID,  CSR_MARCHID,   CSR_MIMPID,     CSR_MHARTID,
  CSR_MSTATUS,    CSR_MISA,      CSR_MIE,        CSR_MIP,
  CSR_MTVEC,      CSR_MSCRATCH,  CSR_MEPC,       CSR_MCAUSE,     CSR_MTVAL,
  CSR_MTVT,       CSR_MNXTI,     CSR_MINTTHRESH, CSR_MINTSTATUS,
  CSR_PMPCFG0,    CSR_PMPCFG1,
  CSR_PMPADDR0,   CSR_PMPADDR1,  CSR_PMPADDR2,   CSR_PMPADDR3,
  CSR_PMPADDR4,   CSR_PMPADDR5,  CSR_PMPADDR6,   CSR_PMPADDR7,
  CSR_MCYCLE,     CSR_MCYCLEH,   CSR_MINSTRET,   CSR_MINSTRETH,
  CSR_MCOUNTEREN, CSR_MCOUNTINHIBIT : return 1'b1;
  default                           : return 1'b0;
 endcase
endfunction

// 1 = status CSR: it changes how younger instructions decode or run, so the
// controller holds them in ID until this one has finished (ID spec 8.5)
function automatic logic csr_is_status (input logic [11:0] addr, input logic we);
 case (addr)
  CSR_MSTATUS,  CSR_MCOUNTEREN, CSR_MEPC,     CSR_MTVEC,     CSR_MCAUSE,
  CSR_MCYCLE,   CSR_MCYCLEH,    CSR_MINSTRET, CSR_MINSTRETH, CSR_MCOUNTINHIBIT,
  CSR_CYCLE,    CSR_CYCLEH,     CSR_INSTRET,  CSR_INSTRETH,
  CSR_MNXTI         : return 1'b1;   // read or written
  CSR_FRM, CSR_FCSR : return we;     // only when written
  default           : return 1'b0;
 endcase
endfunction

endpackage
