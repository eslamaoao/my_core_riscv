// -----------------------------------------------------------------------------
// File   : core_pkg.sv
// Owner  : Eslam Ashraf (first version)
// Brief  : Names, codes and records shared by all pipeline stages
// Spec   : ID spec 3.1 to 3.4, EX spec 3.5, MEM spec 3.4 and 3.9, WB spec 1.4
// -----------------------------------------------------------------------------
// A package makes no hardware. It only gives names to values, so no stage types
// a code by hand and a wrong width is found at compile time.
//
// Every stage imports this file: tell the other owners before you change it.
//
// Contents
//   1. Privilege modes and exception causes
//   2. Operation codes that ID sends to EX
//   3. CSR addresses
//   4. IF/ID record: what IF gives to ID
//   5. ID/EX record: what ID gives to EX
//   6. EX/MEM record: what EX gives to MEM
//   7. MEM/WB record: what MEM gives to WB
//   8. Data port: requests to the memories, and their answers
//   9. CSR access from EX
//  10. Physical memory protection (PMP)
// -----------------------------------------------------------------------------

package core_pkg;

// =============================================================================
// 1. Privilege modes and exception causes
// =============================================================================

typedef enum logic [1:0]
{
  PRIV_U = 2'b00,                    // user mode
  PRIV_M = 2'b11                     // machine mode
} priv_mode_e;

// The value written to mcause.
// ID finds causes 1 and 2, the LSU 4 to 7, the trap unit 3, 8 and 11.
typedef enum logic [4:0]
{
  EXC_NONE               = 5'd0,     // no exception
  EXC_INSTR_ACCESS_FAULT = 5'd1,     // the instruction fetch failed
  EXC_ILLEGAL_INSTR      = 5'd2,     // illegal instruction
  EXC_BREAKPOINT         = 5'd3,     // EBREAK
  EXC_LOAD_MISALIGNED    = 5'd4,     // LR.W
  EXC_LOAD_ACCESS_FAULT  = 5'd5,     // loads and LR.W
  EXC_STORE_MISALIGNED   = 5'd6,     // SC.W and AMO
  EXC_STORE_ACCESS_FAULT = 5'd7,     // stores, SC.W and AMO
  EXC_ECALL_U            = 5'd8,     // ECALL from user mode
  EXC_ECALL_M            = 5'd11     // ECALL from machine mode
} exc_cause_e;

// =============================================================================
// 2. Operation codes that ID sends to EX
// =============================================================================

// ALU operation
typedef enum logic [3:0]
{
  ALU_ADD    = 4'b0000,
  ALU_SUB    = 4'b0001,
  ALU_SLL    = 4'b0010,
  ALU_SLT    = 4'b0011,
  ALU_SLTU   = 4'b0100,
  ALU_XOR    = 4'b0101,
  ALU_SRL    = 4'b0110,
  ALU_SRA    = 4'b0111,
  ALU_OR     = 4'b1000,
  ALU_AND    = 4'b1001,
  ALU_PASS_A = 4'b1010,              // result = input A
  ALU_PASS_B = 4'b1011               // result = input B
} alu_op_e;

// ALU input A
typedef enum logic [1:0]
{
  SRC_A_RS1  = 2'b00,
  SRC_A_PC   = 2'b01,
  SRC_A_ZERO = 2'b10
} alu_src_a_e;

// ALU input B
typedef enum logic
{
  SRC_B_RS2 = 1'b0,
  SRC_B_IMM = 1'b1
} alu_src_b_e;

// Where the value written to rd comes from
typedef enum logic [1:0]
{
  WB_SEL_ALU     = 2'b00,            // ALU, multiplier, divider or FPU
  WB_SEL_MEM     = 2'b01,            // memory
  WB_SEL_PC_LINK = 2'b10,            // return address of JAL and JALR
  WB_SEL_CSR     = 2'b11             // old value of the CSR
} wb_sel_e;

// M extension operation. Same code as funct3.
typedef enum logic [2:0]
{
  MD_MUL    = 3'b000,
  MD_MULH   = 3'b001,
  MD_MULHSU = 3'b010,
  MD_MULHU  = 3'b011,
  MD_DIV    = 3'b100,
  MD_DIVU   = 3'b101,
  MD_REM    = 3'b110,
  MD_REMU   = 3'b111
} md_op_e;

// A extension operation. Same code as inst[31:27].
typedef enum logic [4:0]
{
  AMO_ADD  = 5'b00000,
  AMO_SWAP = 5'b00001,
  AMO_LR   = 5'b00010,               // load-reserved
  AMO_SC   = 5'b00011,               // store-conditional
  AMO_XOR  = 5'b00100,
  AMO_OR   = 5'b01000,
  AMO_AND  = 5'b01100,
  AMO_MIN  = 5'b10000,
  AMO_MAX  = 5'b10100,
  AMO_MINU = 5'b11000,
  AMO_MAXU = 5'b11100
} amo_op_e;

// CSR operation. Same code as funct3[1:0].
typedef enum logic [1:0]
{
  CSR_OP_NONE  = 2'b00,
  CSR_OP_WRITE = 2'b01,              // CSRRW, CSRRWI
  CSR_OP_SET   = 2'b10,              // CSRRS, CSRRSI
  CSR_OP_CLEAR = 2'b11               // CSRRC, CSRRCI
} csr_op_e;

// Zfinx operation
typedef enum logic [4:0]
{
  FP_ADD      = 5'b00000,
  FP_SUB      = 5'b00001,
  FP_MUL      = 5'b00010,
  FP_DIV      = 5'b00011,
  FP_SQRT     = 5'b00100,
  FP_SGNJ     = 5'b00101,
  FP_SGNJN    = 5'b00110,
  FP_SGNJX    = 5'b00111,
  FP_MIN      = 5'b01000,
  FP_MAX      = 5'b01001,
  FP_CVT_W_S  = 5'b01010,            // float to signed integer
  FP_CVT_WU_S = 5'b01011,            // float to unsigned integer
  FP_CVT_S_W  = 5'b01100,            // signed integer to float
  FP_CVT_S_WU = 5'b01101,            // unsigned integer to float
  FP_EQ       = 5'b01110,
  FP_LT       = 5'b01111,
  FP_LE       = 5'b10000,
  FP_CLASS    = 5'b10001,
  FP_MADD     = 5'b10010,            //  (rs1 x rs2) + rs3
  FP_MSUB     = 5'b10011,            //  (rs1 x rs2) - rs3
  FP_NMSUB    = 5'b10100,            // -(rs1 x rs2) + rs3
  FP_NMADD    = 5'b10101             // -(rs1 x rs2) - rs3
} fp_op_e;

// Rounding mode: the rm field of an instruction, and the frm CSR.
// Codes 101 and 110 are reserved.
typedef enum logic [2:0]
{
  RM_RNE = 3'b000,                   // to nearest, ties to even
  RM_RTZ = 3'b001,                   // towards zero
  RM_RDN = 3'b010,                   // down
  RM_RUP = 3'b011,                   // up
  RM_RMM = 3'b100,                   // to nearest, ties away from zero
  RM_DYN = 3'b111                    // rm field only: use the frm CSR
} fp_rm_e;

// =============================================================================
// 3. CSR addresses (list of implemented CSRs: WB spec, section 2.1)
// =============================================================================
// Bits [11:10] = 11 : the CSR is read-only.
// Bits [9:8]        : lowest privilege mode that may use it (00 = U, 11 = M).

typedef enum logic [11:0]
{
  // Floating point, user mode
  CSR_FFLAGS        = 12'h001,
  CSR_FRM           = 12'h002,
  CSR_FCSR          = 12'h003,

  // Counters that user mode can read
  CSR_CYCLE         = 12'hC00,
  CSR_INSTRET       = 12'hC02,
  CSR_CYCLEH        = 12'hC80,
  CSR_INSTRETH      = 12'hC82,

  // Machine identification
  CSR_MVENDORID     = 12'hF11,
  CSR_MARCHID       = 12'hF12,
  CSR_MIMPID        = 12'hF13,
  CSR_MHARTID       = 12'hF14,

  // Machine setup and trap handling
  CSR_MSTATUS       = 12'h300,
  CSR_MISA          = 12'h301,
  CSR_MIE           = 12'h304,
  CSR_MTVEC         = 12'h305,
  CSR_MCOUNTEREN    = 12'h306,
  CSR_MCOUNTINHIBIT = 12'h320,
  CSR_MSCRATCH      = 12'h340,
  CSR_MEPC          = 12'h341,
  CSR_MCAUSE        = 12'h342,
  CSR_MTVAL         = 12'h343,
  CSR_MIP           = 12'h344,

  // CLIC. These can still change with the CLIC version (WB spec, decision 1).
  CSR_MTVT          = 12'h307,
  CSR_MNXTI         = 12'h345,
  CSR_MINTTHRESH    = 12'h347,
  CSR_MINTSTATUS    = 12'hFB1,

  // Physical memory protection, 8 regions
  CSR_PMPCFG0       = 12'h3A0,
  CSR_PMPCFG1       = 12'h3A1,
  CSR_PMPADDR0      = 12'h3B0,
  CSR_PMPADDR1      = 12'h3B1,
  CSR_PMPADDR2      = 12'h3B2,
  CSR_PMPADDR3      = 12'h3B3,
  CSR_PMPADDR4      = 12'h3B4,
  CSR_PMPADDR5      = 12'h3B5,
  CSR_PMPADDR6      = 12'h3B6,
  CSR_PMPADDR7      = 12'h3B7,

  // Machine counters
  CSR_MCYCLE        = 12'hB00,
  CSR_MINSTRET      = 12'hB02,
  CSR_MCYCLEH       = 12'hB80,
  CSR_MINSTRETH     = 12'hB82
} csr_addr_e;

// Bit numbers in mcounteren. 1 = user mode may read that counter.
localparam int unsigned MCOUNTEREN_CY = 0;     // cycle, cycleh
localparam int unsigned MCOUNTEREN_TM = 1;     // time (this core has no time CSR yet)
localparam int unsigned MCOUNTEREN_IR = 2;     // instret, instreth

// =============================================================================
// 4. IF/ID record: what IF gives to ID (ID spec 3.1)
// =============================================================================
// The register itself is inside IF. The name of the IF port is on the right.

typedef struct packed
{
  logic        valid;                // 1 = real instruction, 0 = bubble     id_valid_o
  logic [31:0] pc;                   // address of the instruction           id_pc_o
  logic [31:0] instr;                // instruction, expanded to 32 bits     id_instr_o
  logic [31:0] instr_orig;           // bits as fetched, for mtval           id_instr_raw_o
  logic        is_compressed;        // it was a 16-bit instruction          id_is_compressed_o
  logic        illegal_c;            // it was a reserved 16-bit encoding    id_illegal_c_o
  logic        fetch_fault;          // the fetch failed                     id_fetch_fault_o
  logic [31:0] fault_addr;           // address that failed                  id_fault_addr_o
  logic [1:0]  fault_cause;          // why it failed, for debug only        id_fault_cause_o
  logic        fault_vec;            // failed on a CLIC vector-table read   id_vec_o
} if_id_t;

// =============================================================================
// 5. ID/EX record: what ID gives to EX (ID spec 3.2)
// =============================================================================

// What the instruction does. The decoder fills in this part.
typedef struct packed
{
  // ALU
  alu_op_e     alu_op;               // operation
  alu_src_a_e  alu_src_a;            // input A: rs1, PC or zero
  alu_src_b_e  alu_src_b;            // input B: rs2 or immediate

  // Branches and jumps
  logic        branch;               // conditional branch, condition in funct3
  logic        jal;                  // jump to PC + imm
  logic        jalr;                 // jump to rs1 + imm

  // M extension
  logic        md_en;                // multiply, divide or remainder
  md_op_e      md_op;                // which one

  // Zfinx
  logic        fp_en;                // floating-point instruction
  fp_op_e      fp_op;                // which one
  fp_rm_e      fp_rm;                // final rounding mode, never RM_DYN

  // Memory
  logic        mem_read;             // load, size and sign in funct3
  logic        mem_write;            // store, size in funct3
  logic        amo_en;               // LR, SC or AMO
  amo_op_e     amo_op;               // which one
  logic        amo_aq;               // acquire bit
  logic        amo_rl;               // release bit

  // CSR
  logic        csr_en;               // CSR instruction
  csr_op_e     csr_op;               // write, set or clear
  logic        csr_imm;              // 1 = source is the immediate, 0 = rs1
  logic        csr_status;           // status CSR: the next instruction must wait
  logic [11:0] csr_addr;             // CSR address
  logic        csr_we;               // the CSR is really written
  logic        csr_re;               // the CSR is really read

  // Write-back
  logic        reg_write;            // write rd (already 0 when rd is x0)
  wb_sel_e     wb_sel;               // which value goes to rd

  // System
  logic        fence;
  logic        fence_i;
  logic        ecall;
  logic        ebreak;
  logic        mret;
  logic        wfi;
} ctrl_t;

// Does the instruction trap? This part travels with it to the trap unit in WB.
typedef struct packed
{
  logic        valid;                // 1 = this instruction must trap
  exc_cause_e  cause;                // value for mcause
  logic [31:0] tval;                 // value for mtval
  logic        vec;                  // fetch fault on a CLIC vector-table read
} exc_t;

typedef struct packed
{
  logic        valid;                // 1 = real instruction, 0 = bubble
  logic [31:0] pc;                   // address of the instruction
  logic [31:0] pc_link;              // address after it: PC + 2 or PC + 4
  logic [31:0] rs1_data;             // final value of rs1, already forwarded
  logic [31:0] rs2_data;             // final value of rs2, already forwarded
  logic [31:0] rs3_data;             // final value of rs3, already forwarded
  logic [31:0] imm;                  // sign-extended immediate
  logic [4:0]  rd;                   // destination register number
  logic [2:0]  funct3;               // branch condition, or load/store size and sign
  ctrl_t       ctrl;                 // what the instruction does
  exc_t        exc;                  // does it trap?
} id_ex_t;

// All fields 0 = "do nothing".
localparam ctrl_t  CTRL_NONE    = '0;
localparam exc_t   NO_EXCEPTION = '0;
localparam id_ex_t ID_EX_BUBBLE = '0;

// =============================================================================
// 6. EX/MEM record: what EX gives to MEM (EX spec 3.5)
// =============================================================================
// FENCE stops in EX: all memory accesses already happen in program order.

// Instructions that the trap unit and the controller handle
typedef struct packed
{
  logic        ecall;
  logic        ebreak;
  logic        mret;
  logic        wfi;
} system_t;

// What the load/store unit remembers about its instruction until the answer is
// here (MEM spec 4.5)
typedef struct packed
{
  logic        is_mem;               // load, store or atomic
  logic        is_store;             // an error is a store fault, not a load fault
  logic        sc_failed;            // SC without a reservation: nothing was sent
  logic        first_failed;         // the first of its two accesses had an error
} lsu_info_t;

typedef struct packed
{
  logic        valid;                // 1 = real instruction, 0 = bubble
  logic [31:0] pc;                   // address of the instruction
  logic [31:0] result;               // value for rd. Loads, stores, atomics: the address
  logic [4:0]  rd;                   // destination register number
  logic        reg_write;            // write rd (0 when the instruction traps)
  wb_sel_e     wb_sel;               // WB_SEL_ALU = result, WB_SEL_MEM = memory data
  logic        csr_status;           // status CSR: ID must wait
  lsu_info_t   lsu;
  system_t     sys;
  exc_t        exc;
} ex_mem_t;

localparam ex_mem_t EX_MEM_BUBBLE = '0;

// =============================================================================
// 7. MEM/WB record: what MEM gives to WB (MEM spec 3.4, WB spec 1.4)
// =============================================================================

typedef struct packed
{
  logic        valid;                // 1 = real instruction, 0 = bubble
  logic [31:0] pc;                   // address of the instruction
  logic [31:0] result;               // value for rd from EX
  logic [31:0] load_data;            // value for rd from memory
  logic [4:0]  rd;
  logic        reg_write;
  wb_sel_e     wb_sel;
  logic        csr_status;
  system_t     sys;
  exc_t        exc;                  // now with bus and memory errors
} mem_wb_t;

localparam mem_wb_t MEM_WB_BUBBLE = '0;

// =============================================================================
// 8. Data port: requests to the memories, and their answers (MEM spec 3.9)
// =============================================================================
// The rules are those of OBI: a request stays until gnt = 1, and its answer comes
// one cycle later or more.

typedef struct packed
{
  logic        req;
  logic [31:0] addr;                 // word address, bits [1:0] = 00
  logic        we;                   // 1 = write
  logic [3:0]  be;                   // byte enables
  logic [31:0] wdata;                // already in the right byte lanes
  logic        lock;                 // nobody may come between this and the next one
  logic        machine;              // made with the rights of machine mode
} data_req_t;

typedef struct packed
{
  logic        gnt;                  // request accepted in this cycle
  logic        rvalid;               // the answer is here
  logic [31:0] rdata;
  logic        err;                  // the access failed (with rvalid)
} data_rsp_t;

// Load, store or atomic in EX, on its way to the load/store unit (EX spec 3.10)
typedef struct packed
{
  logic        valid;                // a real memory instruction, without exception
  logic [31:0] addr;                 // rs1 + offset
  logic [31:0] addr_plus_4;          // for the second word, if there is one
  logic [31:0] wdata;                // rs2
  logic        read;                 // loads, LR and AMO
  logic        write;                // stores, SC and AMO
  logic [1:0]  size;                 // 00 byte, 01 half-word, 10 word
  logic        zero_extend;          // LBU and LHU
  logic        atomic;               // LR, SC or AMO
  amo_op_e     amo_op;
} lsu_req_t;

// a + b + c, almost as fast as a + b. The first step turns the three numbers into two. It
// works on every bit alone, so only one long carry is left.
function automatic logic [31:0] add_3(input logic [31:0] a, input logic [31:0] b, input logic [31:0] c);
  logic [31:0] sum;
  logic [31:0] carry;

  sum   = a ^ b ^ c;
  carry = (a & b) | (a & c) | (b & c);
  add_3 = sum + {carry[30:0], 1'b0};
endfunction

// =============================================================================
// 9. CSR access from EX (EX spec 3.8)
// =============================================================================

typedef struct packed
{
  logic [11:0] addr;
  csr_op_e     op;                   // write, set or clear
  logic [31:0] wdata;                // rs1 or the 5-bit immediate
  logic        we;                   // really write it in this cycle
} csr_req_t;

// A write to one of these changes the memory protection rules.
function automatic logic csr_is_pmp(input logic [11:0] addr);
  unique case (addr)
   CSR_PMPCFG0,  CSR_PMPCFG1,
   CSR_PMPADDR0, CSR_PMPADDR1, CSR_PMPADDR2, CSR_PMPADDR3,
   CSR_PMPADDR4, CSR_PMPADDR5, CSR_PMPADDR6, CSR_PMPADDR7 : csr_is_pmp = 1'b1;
   default                                                : csr_is_pmp = 1'b0;
  endcase
endfunction

// Flags of a floating-point operation, in the order of the fflags CSR
typedef struct packed
{
  logic        nv;                   // invalid operation
  logic        dz;                   // divide by zero
  logic        of;                   // overflow
  logic        uf;                   // underflow
  logic        nx;                   // inexact
} fflags_t;

// =============================================================================
// 10. Physical memory protection (IF spec 7)
// =============================================================================

localparam int unsigned PMP_REGIONS = 8;

// How a region gives its address range
typedef enum logic [1:0]
{
  PMP_OFF   = 2'b00,                 // region not used
  PMP_TOR   = 2'b01,                 // from the address of the region before to this one
  PMP_NA4   = 2'b10,                 // one word
  PMP_NAPOT = 2'b11                  // a power of two, 8 bytes or more
} pmp_mode_e;

// One byte of pmpcfg0 or pmpcfg1
typedef struct packed
{
  logic        lock;                 // the rule is also for machine mode
  logic [1:0]  zero;
  pmp_mode_e   mode;
  logic        x;                    // may execute
  logic        w;                    // may write
  logic        r;                    // may read
} pmp_cfg_t;

typedef struct packed
{
  pmp_cfg_t [PMP_REGIONS-1:0]        cfg;
  logic     [PMP_REGIONS-1:0] [31:0] addr;    // address / 4
} pmp_t;

endpackage
