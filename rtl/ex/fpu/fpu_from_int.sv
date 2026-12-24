// -----------------------------------------------------------------------------
// File   : fpu_from_int.sv
// Owner  : Eslam Ashraf
// Brief  : FCVT.S.W and FCVT.S.WU: integer to float
// Spec   : EX stage specification, section 4.4
// -----------------------------------------------------------------------------
//   cycle 1   take the absolute value and move its first 1 to the top
//   cycle 2   round: a float keeps only 24 of the 32 bits
// -----------------------------------------------------------------------------

module fpu_from_int
  import core_pkg::*, fpu_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_is_unsigned,
  input  fp_rm_e      i_rm,
  input  logic [31:0] i_a,

  output logic [31:0] o_result,
  output fflags_t     o_flags
);

logic        negative;
logic [31:0] absolute;
logic [31:0] normal;
logic [4:0]  zeros;

assign negative = !i_is_unsigned && i_a[31];
assign absolute = negative ? -i_a : i_a;

fpu_normalizer #(.WIDTH(32)) u_normalizer
(
  .i_data  (absolute),
  .o_data  (normal),
  .o_count (zeros)
);

fp_exact_t exact;
logic      is_zero;

always_ff @(posedge i_clk)
 begin
  is_zero      <= (i_a == 32'd0);
  exact.sign   <= negative;
  exact.exp    <= 10'sd31 - $signed({5'b0, zeros});
  exact.mant   <= normal[31:8];
  exact.guard  <= normal[7];
  exact.sticky <= (normal[6:0] != '0);
 end

logic [31:0] rounded;
fflags_t     round_flags;

fpu_round u_round
(
  .i_clk   (i_clk),
  .i_exact (exact),
  .i_rm    (i_rm),
  .o_float (rounded),
  .o_flags (round_flags)
);

assign o_result = is_zero ? 32'd0 : rounded;
assign o_flags  = is_zero ? '0    : round_flags;

endmodule
