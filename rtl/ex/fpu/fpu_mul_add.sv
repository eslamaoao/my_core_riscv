// -----------------------------------------------------------------------------
// File   : fpu_mul_add.sv
// Owner  : Eslam Ashraf
// Brief  : Add, subtract, multiply and the four fused multiply-adds
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
// All seven instructions are the same calculation, (x * y) + z:
//
//   FADD, FSUB      (a * 1.0) + b      with the sign of b turned for FSUB
//   FMUL            (a * b)   + 0
//   FMADD and co    (a * b)   + c      with the signs turned as needed
//
// "Fused" means that only the final sum is rounded, not the product. So the sum
// must be exact. It is made in a window of 74 bits:
//
//   bit  73       50 49 48 47                    0
//        [ addend  ] [ 0 ] [      product        ]
//
// The product stays in its place. The addend starts on the left and moves to the
// right until both have the same weight. If it is so large that it would have to
// move left, the product is only a tiny rest, and two empty bits between them
// are enough to round correctly.
//
//   step 1   take the numbers apart, multiply
//   step 2   move the addend into place, add
//   step 3   move the first 1 of the sum to the top
//   step 4   round
//
// LAT is the number of pipeline registers. The instruction needs LAT + 1 cycles.
//   1 = after step 1,   2 = also after step 2,   3 = also after step 3,
//   4 = also in the middle of step 4,   5 = also in the middle of step 1
// -----------------------------------------------------------------------------

module fpu_mul_add
  import core_pkg::*, fpu_pkg::*;
#(
  parameter int unsigned LAT = 1
)
(
  input  logic        i_clk,
  input  fp_op_e      i_op,
  input  fp_rm_e      i_rm,
  input  logic [31:0] i_a,
  input  logic [31:0] i_b,
  input  logic [31:0] i_c,

  output logic [31:0] o_result,
  output fflags_t     o_flags
);

// Results that need no calculation: NaN and infinity
typedef struct packed
{
  logic        is_special;
  logic [31:0] result;
  logic        invalid;                // the NV flag
} special_t;

typedef struct packed
{
  fp_num_t           x;
  fp_num_t           y;
  fp_num_t           z;
} operands_t;

typedef struct packed
{
  special_t          special;
  logic              product_sign;
  logic              addend_sign;
  logic [47:0]       product;
  logic [23:0]       addend;
  logic [6:0]        shift;            // how far the addend moves
  logic signed [9:0] exp;              // exponent of bit 73 of the window
} product_t;

typedef struct packed
{
  special_t          special;
  logic              sign;
  logic              is_zero;
  logic [75:0]       sum;              // carry bit, window, sticky bit
  logic signed [9:0] exp;              // exponent of bit 74 of the sum
} sum_t;

typedef struct packed
{
  special_t          special;
  logic              is_zero;
  fp_exact_t         exact;
} normal_t;

localparam logic [6:0] SHIFT_MAX = 7'd74;       // the addend has left the window

// =============================================================================
// Step 1. Take the numbers apart and multiply
// =============================================================================

logic              is_add_sub;
logic              is_mul;
logic              negate_product;
logic              negate_addend;
logic [31:0]       y_float;
logic [31:0]       z_float;
operands_t         operands;
fp_num_t           x;
fp_num_t           y;
fp_num_t           z;
logic              product_inf;
logic              product_zero;
logic signed [9:0] product_exp;
logic signed [9:0] distance;           // from the top of the window to the addend
logic              addend_is_huge;     // it would have to move left
product_t          s1;                 // result of step 1

assign is_add_sub     = (i_op == FP_ADD)   || (i_op == FP_SUB);
assign is_mul         = (i_op == FP_MUL);
assign negate_product = (i_op == FP_NMSUB) || (i_op == FP_NMADD);
assign negate_addend  = (i_op == FP_SUB)   || (i_op == FP_MSUB) || (i_op == FP_NMADD);

assign y_float        = is_add_sub ? ONE : i_b;

always_comb
 begin
  if (is_add_sub)
   begin
    z_float = i_b;
   end
  else if (is_mul)
   begin
    z_float = 32'd0;
   end
  else
   begin
    z_float = i_c;
   end
 end

fpu_unpack u_unpack_x (.i_float (i_a),     .o_num (operands.x));
fpu_unpack u_unpack_y (.i_float (y_float), .o_num (operands.y));
fpu_unpack u_unpack_z (.i_float (z_float), .o_num (operands.z));

fpu_pipe #(.WIDTH($bits(operands_t)), .ENABLE(LAT >= 5)) u_pipe_0
(
  .i_clk  (i_clk),
  .i_data (operands),
  .o_data ({x, y, z})
);

assign product_inf    = x.is_inf  || y.is_inf;
assign product_zero   = x.is_zero || y.is_zero;
assign product_exp    = x.exp + y.exp;

// Bit 46 of the product has the weight 2^product_exp, so bit 73 has 2^27 times
// more. The addend starts there.
assign distance       = (product_exp + 10'sd27) - z.exp;
assign addend_is_huge = !z.is_zero && (product_zero || (distance < 10'sd0));

always_comb
 begin
  s1.product_sign = x.sign ^ y.sign ^ negate_product;

  // x * y + 0 keeps the sign of the product, also when the product is 0
  s1.addend_sign  = is_mul ? s1.product_sign : (z.sign ^ negate_addend);

  s1.product      = x.mant * y.mant;                       // 0 if x or y is 0
  s1.addend       = z.mant;

  if (addend_is_huge)
   begin
    s1.shift = 7'd0;
    s1.exp   = z.exp;
   end
  else
   begin
    s1.shift = (distance > $signed({3'b0, SHIFT_MAX})) ? SHIFT_MAX : distance[6:0];
    s1.exp   = product_exp + 10'sd27;
   end
 end

// Invalid: a signalling NaN, infinity * 0, or infinity - infinity
always_comb
 begin
  s1.special.invalid = x.is_snan || y.is_snan || z.is_snan ||
                       (x.is_inf && y.is_zero) || (x.is_zero && y.is_inf) ||
                       (product_inf && z.is_inf && !x.is_nan && !y.is_nan &&
                        (s1.product_sign != s1.addend_sign));

  if (x.is_nan || y.is_nan || z.is_nan || s1.special.invalid)
   begin
    s1.special.is_special = 1'b1;
    s1.special.result     = CANONICAL_NAN;
   end
  else
   begin
    s1.special.is_special = product_inf || z.is_inf;
    s1.special.result     = {product_inf ? s1.product_sign : s1.addend_sign, 31'h7F80_0000};
   end
 end

product_t s2_in;

fpu_pipe #(.WIDTH($bits(product_t)), .ENABLE(LAT >= 1)) u_pipe_1
(
  .i_clk  (i_clk),
  .i_data (s1),
  .o_data (s2_in)
);

// =============================================================================
// Step 2. Move the addend into place and add
// =============================================================================

logic [97:0] moved;                    // window, and the bits that fall out of it
logic [75:0] product_term;
logic [75:0] addend_term;
logic        subtract;
logic [76:0] total;
logic        negative;                 // the addend was larger
sum_t        s2;                       // result of step 2

assign moved        = {s2_in.addend, 74'b0} >> s2_in.shift;

// Bit 0 is the sticky bit: 1 if anything fell out of the window.
assign product_term = {1'b0, 26'b0, s2_in.product, 1'b0};
assign addend_term  = {1'b0, moved[97:24], moved[23:0] != '0};

assign subtract     = (s2_in.product_sign != s2_in.addend_sign);

// One adder does both: product - addend = product + (addend with all bits turned) + 1.
// If the addend is larger, the result is negative and is turned back.
assign total        = {1'b0, product_term} + {subtract, addend_term ^ {76{subtract}}} + {76'd0, subtract};
assign negative     = subtract && total[76];

always_comb
 begin
  s2.special = s2_in.special;
  s2.exp     = s2_in.exp;
  s2.sign    = negative ? s2_in.addend_sign : s2_in.product_sign;
  s2.sum     = negative ? -total[75:0]      : total[75:0];
  s2.is_zero = (s2.sum == '0);
 end

// x - x is +0, or -0 when rounding down. (-0) + (-0) stays -0.
sum_t s3_in;
sum_t s2_signed;

always_comb
 begin
  s2_signed = s2;

  if (s2.is_zero && subtract)
   begin
    s2_signed.sign = (i_rm == RM_RDN);
   end
 end

fpu_pipe #(.WIDTH($bits(sum_t)), .ENABLE(LAT >= 2)) u_pipe_2
(
  .i_clk  (i_clk),
  .i_data (s2_signed),
  .o_data (s3_in)
);

// =============================================================================
// Step 3. Move the first 1 of the sum to the top
// =============================================================================

logic [75:0] normal;
logic [6:0]  zeros;
normal_t     s3;                       // result of step 3
normal_t     s4_in;

fpu_normalizer #(.WIDTH(76)) u_normalizer
(
  .i_data  (s3_in.sum),
  .o_data  (normal),
  .o_count (zeros)
);

always_comb
 begin
  s3.special      = s3_in.special;
  s3.is_zero      = s3_in.is_zero;
  s3.exact.sign   = s3_in.sign;
  s3.exact.exp    = s3_in.exp + 10'sd1 - $signed({3'b0, zeros});
  s3.exact.mant   = normal[75:52];
  s3.exact.guard  = normal[51];
  s3.exact.sticky = (normal[50:0] != '0);
 end

fpu_pipe #(.WIDTH($bits(normal_t)), .ENABLE(LAT >= 3)) u_pipe_3
(
  .i_clk  (i_clk),
  .i_data (s3),
  .o_data (s4_in)
);

// =============================================================================
// Step 4. Round
// =============================================================================

logic [31:0] rounded;
fflags_t     round_flags;
normal_t     s4_out;                   // together with the rounded number

fpu_round #(.PIPELINE(LAT >= 4)) u_round
(
  .i_clk   (i_clk),
  .i_exact (s4_in.exact),
  .i_rm    (i_rm),
  .o_float (rounded),
  .o_flags (round_flags)
);

fpu_pipe #(.WIDTH($bits(normal_t)), .ENABLE(LAT >= 4)) u_pipe_4
(
  .i_clk  (i_clk),
  .i_data (s4_in),
  .o_data (s4_out)
);

always_comb
 begin
  o_flags = '0;

  if (s4_out.special.is_special)
   begin
    o_result   = s4_out.special.result;
    o_flags.nv = s4_out.special.invalid;
   end
  else if (s4_out.is_zero)
   begin
    o_result   = {s4_out.exact.sign, 31'b0};
   end
  else
   begin
    o_result   = rounded;
    o_flags    = round_flags;
   end
 end

endmodule
