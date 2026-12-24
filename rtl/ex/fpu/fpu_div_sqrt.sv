// -----------------------------------------------------------------------------
// File   : fpu_div_sqrt.sv
// Owner  : Eslam Ashraf
// Brief  : FDIV and FSQRT, two result bits per cycle
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
// Both find the result bit by bit, from left to right, with the same step:
//
//   if (rest >= trial)  the next result bit is 1, and rest = rest - trial
//   rest = 2 * rest
//
//   division       trial = divisor
//   square root    trial = 2 * root so far + weight of the next bit
//
// Example, square root of 2: the first bit is 1 (rest 2 - 1 = 1, doubled 2). For
// the next bit, trial = 2 * 1 + 0.5 = 2.5. That is more than 2, so the bit is 0.
//
//   cycle 1          take the numbers apart
//   cycles 2 to 14   13 x 2 bits. 24 are the mantissa, the rest is for rounding.
//   cycles 15, 16    round
//   cycle 17         the result is ready
//
// The number of cycles never depends on the numbers.
// -----------------------------------------------------------------------------

module fpu_div_sqrt
  import core_pkg::*, fpu_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_is_sqrt,       // 0 = a / b, 1 = square root of a
  input  fp_rm_e      i_rm,
  input  logic [31:0] i_a,
  input  logic [31:0] i_b,

  // Which part of the work happens in this cycle
  input  logic        i_load,
  input  logic        i_step,
  input  logic        i_finish,        // cycle 16: keep the result

  output logic [31:0] o_result,
  output fflags_t     o_flags
);

localparam int unsigned BITS = 26;     // result bits: 1 before the point, 25 after it

typedef logic [27:0] fixed_t;          // 3 bits before the point, 25 after it

typedef struct packed
{
  fixed_t            rest;
  logic [BITS-1:0]   root;             // the result so far, for both operations
  logic [BITS-1:0]   weight;           // the bit that comes next
} state_t;

fp_num_t           a;
fp_num_t           b;
logic              odd;                // square root of a number with an odd exponent

state_t            state;
state_t            middle;             // after the first of the two steps
fixed_t            divisor;
logic signed [9:0] exp;

// =============================================================================
// Cycle 1. Take the numbers apart
// =============================================================================

fpu_unpack u_unpack_a (.i_float (i_a), .o_num (a));
fpu_unpack u_unpack_b (.i_float (i_b), .o_num (b));

// The root of 2^exp is 2^(exp/2). If exp is odd, use 2 * mantissa and exp - 1.
assign odd = i_is_sqrt && a.exp[0];

// =============================================================================
// Cycles 2 to 14. Two steps per cycle
// =============================================================================

function automatic state_t one_step
(
  input state_t now,
  input fixed_t div,                   // the divisor
  input logic   is_sqrt
);
  fixed_t      trial;
  logic [28:0] difference;
  logic        fits;

  trial      = is_sqrt ? ({1'b0, now.root, 1'b0} | {2'b0, now.weight}) : div;
  difference = {1'b0, now.rest} - {1'b0, trial};
  fits       = !difference[28];

  one_step.rest   = fits ? {difference[26:0], 1'b0} : {now.rest[26:0], 1'b0};
  one_step.root   = fits ? (now.root | now.weight) : now.root;
  one_step.weight = now.weight >> 1;
endfunction

assign middle = one_step(state, divisor, i_is_sqrt);

always_ff @(posedge i_clk)
 begin
  if (i_load)
   begin
    state.rest   <= odd ? {1'b0, a.mant, 3'b0} : {2'b0, a.mant, 2'b0};
    state.root   <= '0;
    state.weight <= {1'b1, {BITS-1{1'b0}}};
    divisor      <= {2'b0, b.mant, 2'b0};
    exp          <= i_is_sqrt ? (a.exp >>> 1) : (a.exp - b.exp);
   end
  else if (i_step)
   begin
    state <= one_step(middle, divisor, i_is_sqrt);
   end
 end

// =============================================================================
// Cycles 15 and 16. Round
// =============================================================================
// A quotient of two mantissas can be a little less than 1. Its first bit is then
// 0, and everything moves by one place. A root is never less than 1.

fp_exact_t   exact;
logic [31:0] rounded;
fflags_t     round_flags;
logic        rest_left;

assign rest_left = (state.rest != '0);

always_comb
 begin
  exact.sign = !i_is_sqrt && (i_a[31] ^ i_b[31]);

  if (state.root[BITS-1])
   begin
    exact.exp    = exp;
    exact.mant   = state.root[25:2];
    exact.guard  = state.root[1];
    exact.sticky = state.root[0] || rest_left;
   end
  else
   begin
    exact.exp    = exp - 10'sd1;
    exact.mant   = state.root[24:1];
    exact.guard  = state.root[0];
    exact.sticky = rest_left;
   end
 end

fpu_round #(.PIPELINE(1'b1)) u_round
(
  .i_clk   (i_clk),
  .i_exact (exact),
  .i_rm    (i_rm),
  .o_float (rounded),
  .o_flags (round_flags)
);

// =============================================================================
// Results that need no calculation
// =============================================================================

logic        invalid;
logic        divide_by_zero;
logic        is_special;
logic [31:0] special;
logic        sign;

assign sign = i_a[31] ^ i_b[31];

always_comb
 begin
  divide_by_zero = 1'b0;

  if (i_is_sqrt)
   begin
    invalid    = a.is_snan || (a.sign && !a.is_zero && !a.is_nan);
    is_special = a.is_nan || a.is_zero || a.is_inf || a.sign;
    special    = i_a;                                      // +0, -0 and +infinity
   end
  else
   begin
    invalid    = a.is_snan || b.is_snan ||
                 (a.is_zero && b.is_zero) || (a.is_inf && b.is_inf);
    is_special = a.is_nan || a.is_zero || a.is_inf ||
                 b.is_nan || b.is_zero || b.is_inf;

    if (a.is_inf || b.is_zero)
     begin
      special        = {sign, 31'h7F80_0000};
      divide_by_zero = b.is_zero && !a.is_inf && !a.is_zero && !a.is_nan;
     end
    else
     begin
      special        = {sign, 31'h0000_0000};
     end
   end

  if (invalid || a.is_nan || (b.is_nan && !i_is_sqrt))
   begin
    special = CANONICAL_NAN;
   end
 end

always_ff @(posedge i_clk)
 begin
  if (i_finish)
   begin
    if (is_special)
     begin
      o_result   <= special;
      o_flags    <= '0;
      o_flags.nv <= invalid;
      o_flags.dz <= divide_by_zero;
     end
    else
     begin
      o_result   <= rounded;
      o_flags    <= round_flags;
     end
   end
 end

endmodule
