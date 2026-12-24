// -----------------------------------------------------------------------------
// File   : ex_stage.sv
// Owner  : Eslam Ashraf
// Brief  : EX (execute) stage, top level
// Spec   : EX stage specification
// -----------------------------------------------------------------------------
// EX takes the record from ID and does the work. The operands are final: ID has
// already replaced old register values, so there are no forwarding muxes here.
//
//              +----------------+
//          +-->| rs1 + offset   |--> address, to the load/store unit
//          |   +----------------+
//          |   +----------------+
//          +-->| ex_alu         |-----> +-----+
//          |   | ex_multiplier  |-----> |     |  ex_result    +--------+
//          |   | ex_divider     |-----> | mux |------+------->| EX/MEM |--> MEM
//  ID/EX --+-->| ex_fpu         |-----> |     |      |        +--------+
//          |   | old CSR value  |-----> +-----+      |
//          |   +----------------+                    +--> back to ID (forwarding)
//          |   +----------------+
//          +-->| ex_branch_unit |--> redirect, to the controller and IF
//              +----------------+
//
// Most instructions need one cycle. Divisions and floating-point instructions
// need more, and one counter controls all of them: it counts how long the
// instruction has been in EX. As long as that is not enough, ex_busy = 1.
// -----------------------------------------------------------------------------

module ex_stage
  import core_pkg::*;
#(
  parameter int unsigned MUL_LAT            = 1,     // multiply: 1 or 2 cycles
  parameter int unsigned FPU_ADDMUL_LAT     = 1,     // FP add, multiply: 1 to 5 registers
  parameter int unsigned FPU_OTHERS_LAT     = 1,     // FP compare, convert: 1 or more
  parameter int unsigned FPU_DIVSQRT_CYCLES = 19     // FP divide, root: 17 cycles or more
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,         // active low, released synchronously

  // From ID: the ID/EX register
  input  id_ex_t      i_id_ex,

  // To ID
  output logic [31:0] o_ex_result,     // result of the instruction in EX, for forwarding
  output logic        o_ex_busy,       // it is not finished yet

  // From the pipeline controller
  input  logic        i_mem_waits,     // the instruction in MEM waits: nothing moves
  input  logic        i_ex_flush,      // throw it away: a trap or an interrupt is taken
  input  logic        i_ex_kill,       // an older instruction traps: do nothing
  input  logic        i_id_ex_hold,    // the same instruction stays in EX
  input  logic        i_ex_mem_hold,   // EX/MEM keeps its instruction
  input  logic        i_ex_mem_bubble, // EX/MEM loads a bubble

  // To the pipeline controller. 1 only in the cycle in which the instruction leaves.
  output logic        o_redirect_valid,     // taken branch or jump
  output logic [31:0] o_redirect_pc,
  output logic        o_fence_i,            // FENCE.I
  output logic        o_pmp_write,          // a PMP register is written

  // Load/store unit, request side
  output lsu_req_t    o_lsu_req,
  input  exc_t        i_lsu_exc,       // the access is not allowed
  input  lsu_info_t   i_lsu_info,

  // CSR file
  output csr_req_t    o_csr_req,
  input  logic [31:0] i_csr_rdata,     // old value
  output fflags_t     o_fflags,
  output logic        o_fflags_we,

  // To MEM: the EX/MEM register
  output ex_mem_t     o_ex_mem
);

ctrl_t       ctrl;

// How long the instruction stays
logic [5:0]  cycle;                    // cycles it has already been in EX
logic [5:0]  last_cycle;               // cycle in which its result is ready
logic        real_instr;               // a real instruction that does not trap
logic        leaves_ex;                // it goes to MEM at the end of this cycle, if it
                                       // is not a memory instruction

// Operands and results
logic [31:0] alu_a;
logic [31:0] alu_b;
logic [31:0] alu_result;
logic [31:0] md_a;
logic [31:0] md_b;
logic [31:0] mul_result;
logic [31:0] div_result;
logic [31:0] fpu_result;
logic        is_divide;
logic        taken;

// EX/MEM
logic        send;
exc_t        exc;
ex_mem_t     ex_mem_next;
ex_mem_t     ex_mem;

assign ctrl       = i_id_ex.ctrl;
assign is_divide  = ctrl.md_en && (ctrl.md_op >= MD_DIV);
assign real_instr = i_id_ex.valid && !i_id_ex.exc.valid;

// -----------------------------------------------------------------------------
// 1. How long does the instruction stay in EX? (EX spec 7.1 and 8.1)
// -----------------------------------------------------------------------------

always_comb
 begin
  last_cycle = 6'd0;

  if (is_divide)
   begin
    last_cycle = 6'd32;
   end
  else if (ctrl.md_en)
   begin
    last_cycle = 6'(MUL_LAT - 1);
   end
  else if (ctrl.fp_en)
   begin
    unique case (ctrl.fp_op)
     FP_DIV, FP_SQRT                      : last_cycle = 6'(FPU_DIVSQRT_CYCLES - 1);
     FP_ADD, FP_SUB, FP_MUL,
     FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD : last_cycle = 6'(FPU_ADDMUL_LAT);
     default                              : last_cycle = 6'(FPU_OTHERS_LAT);
    endcase
   end
 end

assign o_ex_busy = real_instr && (cycle < last_cycle);

// The counter stops at the last cycle. The instruction may have to wait there for
// the memory, and its result must not change in that time.
always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    cycle <= 6'd0;
   end
  else if (!i_id_ex_hold)
   begin
    cycle <= 6'd0;                     // the next instruction comes
   end
  else if (cycle < last_cycle)
   begin
    cycle <= cycle + 6'd1;
   end
 end

// Branches, CSR writes and flags change something outside EX, and only in this cycle.
// A load or store can also be held because the memory does not take its request. That
// is left out here on purpose: these instructions never use memory. Otherwise the long
// path "address, protection check, request" would end in the even longer path "redirect,
// protection check, instruction memory".
assign leaves_ex = real_instr && !o_ex_busy && !i_mem_waits && !i_ex_flush && !i_ex_kill;

// -----------------------------------------------------------------------------
// 2. ALU
// -----------------------------------------------------------------------------

always_comb
 begin
  unique case (ctrl.alu_src_a)
   SRC_A_PC   : alu_a = i_id_ex.pc;
   SRC_A_ZERO : alu_a = 32'd0;
   default    : alu_a = i_id_ex.rs1_data;
  endcase
 end

assign alu_b = (ctrl.alu_src_b == SRC_B_IMM) ? i_id_ex.imm : i_id_ex.rs2_data;

ex_alu u_alu
(
  .i_op     (ctrl.alu_op),
  .i_a      (alu_a),
  .i_b      (alu_b),
  .o_result (alu_result)
);

// -----------------------------------------------------------------------------
// 3. Multiplier, divider and floating-point unit
// -----------------------------------------------------------------------------
// A unit that has nothing to do gets zeros. Then its logic does not switch and
// uses no power (EX spec 10.2).

assign md_a = ctrl.md_en ? i_id_ex.rs1_data : 32'd0;
assign md_b = ctrl.md_en ? i_id_ex.rs2_data : 32'd0;

ex_multiplier #(.MUL_LAT(MUL_LAT)) u_multiplier
(
  .i_clk    (i_clk),
  .i_op     (ctrl.md_op),
  .i_a      (md_a),
  .i_b      (md_b),
  .o_result (mul_result)
);

ex_divider u_divider
(
  .i_clk    (i_clk),
  .i_op     (ctrl.md_op),
  .i_a      (md_a),
  .i_b      (md_b),
  .i_load   (is_divide && (cycle == 6'd0)),
  .i_step   (is_divide && (cycle != 6'd0) && (cycle < 6'd32)),
  .o_result (div_result)
);

ex_fpu #(.ADDMUL_LAT(FPU_ADDMUL_LAT)) u_fpu
(
  .i_clk    (i_clk),
  .i_en     (ctrl.fp_en),
  .i_cycle  (cycle),
  .i_op     (ctrl.fp_op),
  .i_rm     (ctrl.fp_rm),
  .i_a      (i_id_ex.rs1_data),
  .i_b      (i_id_ex.rs2_data),
  .i_c      (i_id_ex.rs3_data),
  .o_result (fpu_result),
  .o_flags  (o_fflags)
);

assign o_fflags_we = leaves_ex && ctrl.fp_en;

// -----------------------------------------------------------------------------
// 4. Branches, jumps and FENCE.I (EX spec 5)
// -----------------------------------------------------------------------------

ex_branch_unit u_branch_unit
(
  .i_branch (ctrl.branch),
  .i_jal    (ctrl.jal),
  .i_jalr   (ctrl.jalr),
  .i_funct3 (i_id_ex.funct3),
  .i_pc     (i_id_ex.pc),
  .i_rs1    (i_id_ex.rs1_data),
  .i_rs2    (i_id_ex.rs2_data),
  .i_imm    (i_id_ex.imm),
  .o_taken  (taken),
  .o_target (o_redirect_pc)
);

assign o_redirect_valid = leaves_ex && taken;
assign o_fence_i        = leaves_ex && ctrl.fence_i;

// -----------------------------------------------------------------------------
// 5. CSR access (EX spec 4.6). The CSR file is next to WB.
// -----------------------------------------------------------------------------

assign o_csr_req.addr  = ctrl.csr_addr;
assign o_csr_req.op    = ctrl.csr_op;
assign o_csr_req.wdata = ctrl.csr_imm ? i_id_ex.imm : i_id_ex.rs1_data;
assign o_csr_req.we    = leaves_ex && ctrl.csr_we;

// New protection rules must also hold for the next instruction, so the controller
// fetches it again.
assign o_pmp_write     = o_csr_req.we && csr_is_pmp(ctrl.csr_addr);

// -----------------------------------------------------------------------------
// 6. Request to the load/store unit (EX spec 6.4)
// -----------------------------------------------------------------------------
// The address is rs1 + offset, like the result of the ALU. An atomic has no offset: ID
// sends 0. The address has its own adders, because the way through the ALU is longer, and
// the protection check still comes after it.

assign o_lsu_req.valid       = real_instr && (ctrl.mem_read || ctrl.mem_write || ctrl.amo_en);
assign o_lsu_req.addr        = i_id_ex.rs1_data + i_id_ex.imm;
assign o_lsu_req.addr_plus_4 = add_3(i_id_ex.rs1_data, i_id_ex.imm, 32'd4);
assign o_lsu_req.wdata       = i_id_ex.rs2_data;
assign o_lsu_req.read        = ctrl.mem_read  || (ctrl.amo_en && (ctrl.amo_op != AMO_SC));
assign o_lsu_req.write       = ctrl.mem_write || (ctrl.amo_en && (ctrl.amo_op != AMO_LR));
assign o_lsu_req.size        = ctrl.amo_en ? 2'b10 : i_id_ex.funct3[1:0];
assign o_lsu_req.zero_extend = !ctrl.amo_en && i_id_ex.funct3[2];
assign o_lsu_req.atomic      = ctrl.amo_en;
assign o_lsu_req.amo_op      = ctrl.amo_op;

// -----------------------------------------------------------------------------
// 7. Choose the result (EX spec 6.1)
// -----------------------------------------------------------------------------

always_comb
 begin
  if (is_divide)
   begin
    o_ex_result = div_result;
   end
  else if (ctrl.md_en)
   begin
    o_ex_result = mul_result;
   end
  else if (ctrl.fp_en)
   begin
    o_ex_result = fpu_result;
   end
  else if (ctrl.csr_en)
   begin
    o_ex_result = i_csr_rdata;
   end
  else if (ctrl.jal || ctrl.jalr)
   begin
    o_ex_result = i_id_ex.pc_link;
   end
  else
   begin
    o_ex_result = alu_result;
   end
 end

// -----------------------------------------------------------------------------
// 8. EX/MEM register (EX spec 3.5)
// -----------------------------------------------------------------------------
// As in ID/EX, a bubble only clears the bits that can do something.

// An exception that was found earlier wins. Then nothing was sent to memory.
assign exc  = i_id_ex.exc.valid ? i_id_ex.exc : i_lsu_exc;
assign send = i_id_ex.valid && !i_ex_mem_bubble;

always_comb
 begin
  // Data
  ex_mem_next.pc         = i_id_ex.pc;
  ex_mem_next.result     = o_ex_result;
  ex_mem_next.rd         = i_id_ex.rd;
  ex_mem_next.wb_sel     = (ctrl.wb_sel == WB_SEL_MEM) ? WB_SEL_MEM : WB_SEL_ALU;

  // What it still has to do
  ex_mem_next.valid      = send;
  ex_mem_next.reg_write  = send && ctrl.reg_write && !exc.valid;
  ex_mem_next.csr_status = send && ctrl.csr_status;
  ex_mem_next.lsu        = send ? i_lsu_info   : '0;
  ex_mem_next.exc        = send ? exc          : NO_EXCEPTION;
  ex_mem_next.sys.ecall  = send && ctrl.ecall;
  ex_mem_next.sys.ebreak = send && ctrl.ebreak;
  ex_mem_next.sys.mret   = send && ctrl.mret;
  ex_mem_next.sys.wfi    = send && ctrl.wfi;
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    ex_mem <= EX_MEM_BUBBLE;
   end
  else if (!i_ex_mem_hold)
   begin
    ex_mem <= ex_mem_next;
   end
 end

assign o_ex_mem = ex_mem;

endmodule
