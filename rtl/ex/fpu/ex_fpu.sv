// -----------------------------------------------------------------------------
// File   : ex_fpu.sv
// Owner  : Eslam Ashraf
// Brief  : Floating-point unit: the 22 Zfinx instructions
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
// The instruction stays in EX until its result is ready, and the operands do not
// change in that time. So the unit needs no state machine: i_cycle tells how long
// the instruction has been in EX, and each part knows what to do in which cycle.
//
//   unit                  instructions                             cycles in EX
//   fpu_mul_add           add, subtract, multiply, fused (7)       ADDMUL_LAT + 1
//   fpu_div_sqrt          FDIV, FSQRT (2)                          DIVSQRT_CYCLES
//   fpu_simple            sign, min, max, compare, classify (9)    OTHERS_LAT + 1
//   fpu_to_int, _from_int conversions (4)                          OTHERS_LAT + 1
//
// ex_stage.sv counts the cycles, with the same three parameters.
// -----------------------------------------------------------------------------

module ex_fpu
  import core_pkg::*, fpu_pkg::*;
#(
  parameter int unsigned ADDMUL_LAT = 1
)
(
  input  logic        i_clk,
  input  logic        i_en,            // there is an FP instruction in EX
  input  logic [5:0]  i_cycle,         // 0 = its first cycle in EX
  input  fp_op_e      i_op,
  input  fp_rm_e      i_rm,
  input  logic [31:0] i_a,             // rs1
  input  logic [31:0] i_b,             // rs2
  input  logic [31:0] i_c,             // rs3

  output logic [31:0] o_result,
  output fflags_t     o_flags
);

// The unit gets zeros while there is nothing to do, so its logic does not switch
// and uses no power (EX spec 10.2).
logic [31:0] a;
logic [31:0] b;
logic [31:0] c;

assign a = i_en ? i_a : 32'd0;
assign b = i_en ? i_b : 32'd0;
assign c = i_en ? i_c : 32'd0;

// -----------------------------------------------------------------------------
// Add, subtract, multiply, fused multiply-add
// -----------------------------------------------------------------------------

logic [31:0] mul_add_result;
fflags_t     mul_add_flags;

fpu_mul_add #(.LAT(ADDMUL_LAT)) u_mul_add
(
  .i_clk    (i_clk),
  .i_op     (i_op),
  .i_rm     (i_rm),
  .i_a      (a),
  .i_b      (b),
  .i_c      (c),
  .o_result (mul_add_result),
  .o_flags  (mul_add_flags)
);

// -----------------------------------------------------------------------------
// Divide and square root
// -----------------------------------------------------------------------------

logic [31:0] div_sqrt_result;
fflags_t     div_sqrt_flags;

fpu_div_sqrt u_div_sqrt
(
  .i_clk     (i_clk),
  .i_is_sqrt (i_op == FP_SQRT),
  .i_rm      (i_rm),
  .i_a       (a),
  .i_b       (b),
  .i_load    (i_en && (i_cycle == 6'd0)),
  .i_step    (i_en && (i_cycle >= 6'd1) && (i_cycle <= 6'd13)),
  .i_finish  (i_en && (i_cycle == 6'd15)),
  .o_result  (div_sqrt_result),
  .o_flags   (div_sqrt_flags)
);

// -----------------------------------------------------------------------------
// The other operations. Each has one register inside.
// -----------------------------------------------------------------------------

logic [31:0] simple_next;
logic        simple_invalid_next;
logic [31:0] simple_result;
logic        simple_invalid;
logic [31:0] to_int_result;
fflags_t     to_int_flags;
logic [31:0] from_int_result;
fflags_t     from_int_flags;

fpu_simple u_simple
(
  .i_op      (i_op),
  .i_a       (a),
  .i_b       (b),
  .o_result  (simple_next),
  .o_invalid (simple_invalid_next)
);

always_ff @(posedge i_clk)
 begin
  simple_result  <= simple_next;
  simple_invalid <= simple_invalid_next;
 end

fpu_to_int u_to_int
(
  .i_clk         (i_clk),
  .i_is_unsigned (i_op == FP_CVT_WU_S),
  .i_rm          (i_rm),
  .i_a           (a),
  .o_result      (to_int_result),
  .o_flags       (to_int_flags)
);

fpu_from_int u_from_int
(
  .i_clk         (i_clk),
  .i_is_unsigned (i_op == FP_CVT_S_WU),
  .i_rm          (i_rm),
  .i_a           (a),
  .o_result      (from_int_result),
  .o_flags       (from_int_flags)
);

// -----------------------------------------------------------------------------
// Choose the result
// -----------------------------------------------------------------------------

always_comb
 begin
  unique case (i_op)
   FP_ADD, FP_SUB, FP_MUL,
   FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD :
    begin
     o_result = mul_add_result;
     o_flags  = mul_add_flags;
    end

   FP_DIV, FP_SQRT :
    begin
     o_result = div_sqrt_result;
     o_flags  = div_sqrt_flags;
    end

   FP_CVT_W_S, FP_CVT_WU_S :
    begin
     o_result = to_int_result;
     o_flags  = to_int_flags;
    end

   FP_CVT_S_W, FP_CVT_S_WU :
    begin
     o_result = from_int_result;
     o_flags  = from_int_flags;
    end

   default :
    begin
     o_result   = simple_result;
     o_flags    = '0;
     o_flags.nv = simple_invalid;
    end
  endcase
 end

endmodule
