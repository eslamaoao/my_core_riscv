// -----------------------------------------------------------------------------
// File   : fpu_round.sv
// Owner  : Eslam Ashraf
// Brief  : Rounds an exact result to a float, and finds overflow and underflow
// -----------------------------------------------------------------------------
// A float keeps 24 bits of the exact result. The bits after them only decide
// whether the last bit goes up by one:
//
//   1.01101...01   1        0
//   24 bits        guard    sticky (1 if anything after the guard bit is not 0)
//
//   guard sticky = 00   exact
//                  01   less than half
//                  10   exactly half
//                  11   more than half
//
// Very small results have fewer bits. They are moved to the right first, until
// their exponent is the smallest one that a float can have.
//
// PIPELINE = 1 puts a register between the move and the rounding. The result then comes
// one cycle later.
// -----------------------------------------------------------------------------

module fpu_round
  import core_pkg::*, fpu_pkg::*;
#(
  parameter bit PIPELINE = 1'b0
)
(
  input  logic        i_clk,           // only used with PIPELINE = 1
  input  fp_exact_t   i_exact,         // not 0
  input  fp_rm_e      i_rm,

  output logic [31:0] o_float,
  output fflags_t     o_flags
);

// Does the last bit go up by one?
function automatic logic round_up
(
  input fp_rm_e rm,
  input logic   sign,
  input logic   last,                  // last bit that is kept
  input logic   guard,
  input logic   sticky
);
  unique case (rm)
   RM_RNE  : round_up = guard && (sticky || last);
   RM_RDN  : round_up =  sign && (guard || sticky);
   RM_RUP  : round_up = !sign && (guard || sticky);
   RM_RMM  : round_up = guard;
   default : round_up = 1'b0;                              // RM_RTZ
  endcase
endfunction

// The number after the move
typedef struct packed
{
  logic        sign;
  logic        is_small;               // smaller than the smallest normal number
  logic        reaches_normal;         // but not any more after rounding
  logic [9:0]  field;                  // exponent field, 0 for subnormal numbers
  logic [23:0] mant;
  logic        guard;
  logic        sticky;
} moved_t;

logic [9:0]  distance;
logic [4:0]  shift;                    // 25 or more leaves nothing
logic [49:0] bits;
moved_t      moved;
moved_t      now;                      // after the register, if there is one

logic        up;
logic [32:0] rounded;                  // exponent field and mantissa together
logic        overflow;
logic        to_infinity;              // overflow gives infinity, not the largest number

// -----------------------------------------------------------------------------
// 1. Move small results to the right
// -----------------------------------------------------------------------------

assign moved.sign     = i_exact.sign;
assign moved.is_small = (i_exact.exp < EXP_MIN);
assign distance       = EXP_MIN - i_exact.exp;

always_comb
 begin
  if (!moved.is_small)
   begin
    shift = 5'd0;
   end
  else if (distance > 10'd25)
   begin
    shift = 5'd25;
   end
  else
   begin
    shift = distance[4:0];
   end
 end

assign bits         = {i_exact.mant, i_exact.guard, 25'b0} >> shift;
assign moved.mant   = bits[49:26];
assign moved.guard  = bits[25];
assign moved.sticky = i_exact.sticky || (bits[24:0] != '0);
assign moved.field  = moved.is_small ? 10'd0 : (i_exact.exp + 10'sd127);

// RISC-V looks for underflow after rounding: with unlimited exponents, would the
// rounded result still be smaller than the smallest normal number?
assign moved.reaches_normal = (i_exact.exp == EXP_MIN - 10'sd1) && (i_exact.mant == '1) &&
                              round_up(i_rm, i_exact.sign, 1'b1, i_exact.guard, i_exact.sticky);

fpu_pipe #(.WIDTH($bits(moved_t)), .ENABLE(PIPELINE)) u_pipe
(
  .i_clk  (i_clk),
  .i_data (moved),
  .o_data (now)
);

// -----------------------------------------------------------------------------
// 2. Round
// -----------------------------------------------------------------------------
// If all mantissa bits are 1, adding 1 carries into the exponent field. That is
// exactly what must happen, also from the largest subnormal number to the
// smallest normal one.

assign up      = round_up(i_rm, now.sign, now.mant[0], now.guard, now.sticky);
assign rounded = {now.field, now.mant[22:0]} + {32'b0, up};

// -----------------------------------------------------------------------------
// 3. Result and flags
// -----------------------------------------------------------------------------

assign overflow = (rounded[32:23] >= 10'd255);

always_comb
 begin
  unique case (i_rm)
   RM_RTZ  : to_infinity = 1'b0;
   RM_RDN  : to_infinity = now.sign;
   RM_RUP  : to_infinity = !now.sign;
   default : to_infinity = 1'b1;                           // RM_RNE and RM_RMM
  endcase
 end

always_comb
 begin
  o_float = {now.sign, rounded[30:0]};

  if (overflow)
   begin
    o_float = {now.sign, to_infinity ? 31'h7F80_0000 : 31'h7F7F_FFFF};
   end
 end

always_comb
 begin
  o_flags    = '0;
  o_flags.of = overflow;
  o_flags.nx = overflow || now.guard || now.sticky;
  o_flags.uf = now.is_small && !now.reaches_normal && (now.guard || now.sticky);
 end

endmodule
