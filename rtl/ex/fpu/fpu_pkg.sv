// -----------------------------------------------------------------------------
// File   : fpu_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Names and records used inside the floating-point unit
// -----------------------------------------------------------------------------
// A single-precision number has 1 sign bit, 8 exponent bits and 23 mantissa bits:
//
//   exponent field    mantissa field    meaning
//   255               not 0             NaN (not a number)
//   255               0                 infinity
//   1 to 254          any               normal number, 1.mantissa x 2^(field - 127)
//   0                 not 0             subnormal number, 0.mantissa x 2^-126
//   0                 0                 zero
// -----------------------------------------------------------------------------

package fpu_pkg;

localparam logic [31:0] CANONICAL_NAN = 32'h7FC0_0000;    // every NaN result
localparam logic [31:0] ONE           = 32'h3F80_0000;    // 1.0

// Smallest exponent of a normal number
localparam logic signed [9:0] EXP_MIN = -10'sd126;

// A number taken apart (fpu_unpack.sv). Its value is mant x 2^(exp - 23).
// Subnormal numbers look like normal ones here: bit 23 of mant is always 1,
// except for zero, infinity and NaN.
typedef struct packed
{
  logic              sign;
  logic signed [9:0] exp;
  logic [23:0]       mant;
  logic              is_zero;
  logic              is_inf;
  logic              is_nan;         // any NaN
  logic              is_snan;        // signalling NaN: using it is an invalid operation
} fp_num_t;

// An exact result on its way to rounding (fpu_round.sv)
typedef struct packed
{
  logic              sign;
  logic signed [9:0] exp;
  logic [23:0]       mant;           // the 24 bits that fit into a float
  logic              guard;          // the next bit
  logic              sticky;         // 1 if any bit after it is 1
} fp_exact_t;

endpackage
