// -----------------------------------------------------------------------------
// File   : fpu_simple.sv
// Owner  : Eslam Ashraf
// Brief  : Sign injection, minimum, maximum, compare and classify
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
// None of these needs rounding. Floats can be compared almost like integers:
// after the sign bit, a larger pattern is a larger number.
//
// NaN rules of RISC-V:
//   FMIN, FMAX   if one operand is NaN, the result is the other one
//   FEQ          a quiet NaN is not equal to anything, and that is no error
//   FLT, FLE     any NaN is an invalid operation
// -----------------------------------------------------------------------------

module fpu_simple
  import core_pkg::*, fpu_pkg::*;
(
  input  fp_op_e      i_op,
  input  logic [31:0] i_a,
  input  logic [31:0] i_b,

  output logic [31:0] o_result,
  output logic        o_invalid        // the NV flag
);

logic       sign_a;
logic       a_nan;
logic       b_nan;
logic       a_snan;
logic       b_snan;
logic       any_nan;
logic       both_zero;
logic       equal;
logic       less;                      // a < b, with -0 = +0
logic       a_first;                   // a < b, with -0 < +0, for FMIN and FMAX
logic [9:0] class_bits;

assign sign_a    = i_a[31];
assign a_nan     = (i_a[30:23] == 8'd255) && (i_a[22:0] != '0);
assign b_nan     = (i_b[30:23] == 8'd255) && (i_b[22:0] != '0);
assign a_snan    = a_nan && !i_a[22];
assign b_snan    = b_nan && !i_b[22];
assign any_nan   = a_nan || b_nan;

assign both_zero = (i_a[30:0] == '0) && (i_b[30:0] == '0);
assign equal     = !any_nan && ((i_a == i_b) || both_zero);

// Different signs: the negative one is smaller. Both negative: turn it around.
assign a_first   = (sign_a != i_b[31]) ? sign_a
                                       : ((i_a[30:0] < i_b[30:0]) != sign_a) && (i_a != i_b);
assign less      = !any_nan && a_first && !both_zero;

// FCLASS: exactly one bit is 1
always_comb
 begin
  class_bits    = '0;
  class_bits[0] =  sign_a && (i_a[30:0] == 31'h7F80_0000);                   // -infinity
  class_bits[1] =  sign_a && (i_a[30:23] != '0) && (i_a[30:23] != '1);       // -normal
  class_bits[2] =  sign_a && (i_a[30:23] == '0) && (i_a[22:0] != '0);        // -subnormal
  class_bits[3] =  sign_a && (i_a[30:0] == '0);                              // -0
  class_bits[4] = !sign_a && (i_a[30:0] == '0);                              // +0
  class_bits[5] = !sign_a && (i_a[30:23] == '0) && (i_a[22:0] != '0);        // +subnormal
  class_bits[6] = !sign_a && (i_a[30:23] != '0) && (i_a[30:23] != '1);       // +normal
  class_bits[7] = !sign_a && (i_a[30:0] == 31'h7F80_0000);                   // +infinity
  class_bits[8] = a_snan;                                                    // signalling NaN
  class_bits[9] = a_nan && !a_snan;                                          // quiet NaN
 end

always_comb
 begin
  o_invalid = 1'b0;

  unique case (i_op)
   FP_SGNJ  : o_result = { i_b[31],          i_a[30:0]};
   FP_SGNJN : o_result = {!i_b[31],          i_a[30:0]};
   FP_SGNJX : o_result = { i_b[31] ^ sign_a, i_a[30:0]};

   FP_MIN, FP_MAX :
    begin
     o_invalid = a_snan || b_snan;

     if (a_nan && b_nan)                        o_result = CANONICAL_NAN;
     else if (a_nan)                            o_result = i_b;
     else if (b_nan)                            o_result = i_a;
     else if (a_first == (i_op == FP_MIN))      o_result = i_a;
     else                                       o_result = i_b;
    end

   FP_EQ :
    begin
     o_result  = {31'b0, equal};
     o_invalid = a_snan || b_snan;
    end

   FP_LT :
    begin
     o_result  = {31'b0, less};
     o_invalid = any_nan;
    end

   FP_LE :
    begin
     o_result  = {31'b0, less || equal};
     o_invalid = any_nan;
    end

   FP_CLASS : o_result = {22'b0, class_bits};
   default  : o_result = 32'b0;
  endcase
 end

endmodule
