// -----------------------------------------------------------------------------
// File   : fpu_to_int.sv
// Owner  : Eslam Ashraf
// Brief  : FCVT.W.S and FCVT.WU.S: float to integer
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
//   cycle 1   move the point to the right place
//   cycle 2   round, add the sign, check the range
//
// A number that does not fit gives the nearest integer that exists, and the
// invalid flag. NaN gives the largest integer.
// -----------------------------------------------------------------------------

module fpu_to_int
  import core_pkg::*, fpu_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_is_unsigned,
  input  fp_rm_e      i_rm,
  input  logic [31:0] i_a,

  output logic [31:0] o_result,
  output fflags_t     o_flags
);

fp_num_t           a;
logic signed [9:0] distance;           // how far the point moves
logic [5:0]        shift;
logic [65:0]       moved;              // integer, half bit, rest

fpu_unpack u_unpack (.i_float (i_a), .o_num (a));

// -----------------------------------------------------------------------------
// Cycle 1. Move the point
// -----------------------------------------------------------------------------
// With the exponent 31, the mantissa fills the integer from its top bit. Every
// step less moves it one place to the right.

assign distance = 10'sd31 - a.exp;
assign shift    = (distance > 10'sd34) ? 6'd34 : distance[5:0];
assign moved    = {a.mant, 42'b0} >> shift;

logic [31:0] whole;
logic        guard;
logic        sticky;
logic        too_big;                  // 2^32 or more, or infinity
logic        sign;
logic        is_nan;

always_ff @(posedge i_clk)
 begin
  whole   <= a.is_zero ? 32'd0 : moved[65:34];
  guard   <= !a.is_zero && moved[33];
  sticky  <= !a.is_zero && (moved[32:0] != '0);
  too_big <= a.is_inf || (!a.is_zero && (a.exp > 10'sd31));
  sign    <= a.sign;
  is_nan  <= a.is_nan;
 end

// -----------------------------------------------------------------------------
// Cycle 2. Round and check
// -----------------------------------------------------------------------------

logic        up;
logic [32:0] rounded;
logic        fits;

always_comb
 begin
  unique case (i_rm)
   RM_RNE  : up = guard && (sticky || whole[0]);
   RM_RDN  : up =  sign && (guard || sticky);
   RM_RUP  : up = !sign && (guard || sticky);
   RM_RMM  : up = guard;
   default : up = 1'b0;                                    // RM_RTZ
  endcase
 end

assign rounded = {1'b0, whole} + {32'b0, up};

always_comb
 begin
  if (is_nan || too_big)
   begin
    fits = 1'b0;
   end
  else if (i_is_unsigned)
   begin
    fits = sign ? (rounded == '0) : !rounded[32];
   end
  else
   begin
    fits = sign ? (rounded <= 33'h0_8000_0000) : (rounded < 33'h0_8000_0000);
   end
 end

always_comb
 begin
  o_flags = '0;

  if (fits)
   begin
    o_result   = sign ? -rounded[31:0] : rounded[31:0];
    o_flags.nx = guard || sticky;
   end
  else
   begin
    o_flags.nv = 1'b1;

    if (sign && !is_nan)
     begin
      o_result = i_is_unsigned ? 32'h0000_0000 : 32'h8000_0000;
     end
    else
     begin
      o_result = i_is_unsigned ? 32'hFFFF_FFFF : 32'h7FFF_FFFF;
     end
   end
 end

endmodule
