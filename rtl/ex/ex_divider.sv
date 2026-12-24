// -----------------------------------------------------------------------------
// File   : ex_divider.sv
// Owner  : Eslam Ashraf
// Brief  : DIV, DIVU, REM and REMU, always 33 cycles
// Spec   : EX stage specification, section 4.3
// -----------------------------------------------------------------------------
// It divides as on paper, one bit per cycle, always with positive numbers. The
// sign is added at the end.
//
//   cycle 1          take the absolute values
//   cycles 2 to 33   32 steps. The last step goes straight to the result.
//
// The time never depends on the numbers, so software can rely on it. Nothing
// outside changes before the last cycle, so an interrupt can stop a division: it
// simply starts again later.
//
// Two results are fixed by RISC-V. No division ever traps.
//
//   divide by 0       quotient = all ones,  remainder = the dividend
//   -2^31 / -1        quotient = -2^31,     remainder = 0
//
// The steps give both without extra logic, if the quotient of a division by zero
// is never negated.
// -----------------------------------------------------------------------------

module ex_divider
  import core_pkg::*;
(
  input  logic        i_clk,
  input  md_op_e      i_op,
  input  logic [31:0] i_a,             // dividend
  input  logic [31:0] i_b,             // divisor
  input  logic        i_load,          // first cycle: take the operands
  input  logic        i_step,          // one more step

  output logic [31:0] o_result         // valid in cycle 33
);

logic        is_signed;
logic        want_remainder;
logic        negate_quotient;
logic        negate_remainder;

logic [31:0] divisor;                  // absolute value of b
logic [31:0] remainder;                // what is left so far
logic [31:0] quotient;                 // dividend moves out on the left, quotient
                                       // bits come in on the right
logic [32:0] difference;
logic        fits;                     // the divisor fits: next quotient bit is 1
logic [31:0] remainder_next;
logic [31:0] quotient_next;

assign is_signed        = (i_op == MD_DIV) || (i_op == MD_REM);
assign want_remainder   = (i_op == MD_REM) || (i_op == MD_REMU);

assign negate_quotient  = is_signed && (i_a[31] != i_b[31]) && (i_b != 32'd0);
assign negate_remainder = is_signed && i_a[31];

// One step: bring down the next bit, and subtract the divisor if it fits.
assign difference       = {remainder, quotient[31]} - {1'b0, divisor};
assign fits             = !difference[32];

assign remainder_next   = fits ? difference[31:0] : {remainder[30:0], quotient[31]};
assign quotient_next    = {quotient[30:0], fits};

always_ff @(posedge i_clk)
 begin
  if (i_load)
   begin
    remainder <= 32'd0;
    quotient  <= (is_signed && i_a[31]) ? -i_a : i_a;
    divisor   <= (is_signed && i_b[31]) ? -i_b : i_b;
   end
  else if (i_step)
   begin
    remainder <= remainder_next;
    quotient  <= quotient_next;
   end
 end

always_comb
 begin
  if (want_remainder)
   begin
    o_result = negate_remainder ? -remainder_next : remainder_next;
   end
  else
   begin
    o_result = negate_quotient ? -quotient_next : quotient_next;
   end
 end

endmodule
