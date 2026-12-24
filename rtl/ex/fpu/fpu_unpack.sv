// -----------------------------------------------------------------------------
// File   : fpu_unpack.sv
// Owner  : Eslam Ashraf
// Brief  : Takes a float apart: sign, exponent, mantissa and what kind it is
// -----------------------------------------------------------------------------

module fpu_unpack
  import fpu_pkg::*;
(
  input  logic [31:0] i_float,
  output fp_num_t     o_num
);

logic [7:0]  field;                    // exponent field
logic [22:0] mantissa;
logic [23:0] moved;                    // subnormal mantissa with its first 1 on top
logic [4:0]  zeros;

assign field    = i_float[30:23];
assign mantissa = i_float[22:0];

fpu_normalizer #(.WIDTH(24)) u_normalizer
(
  .i_data  ({1'b0, mantissa}),
  .o_data  (moved),
  .o_count (zeros)
);

always_comb
 begin
  o_num.sign    = i_float[31];
  o_num.is_zero = (field == 8'd0)   && (mantissa == '0);
  o_num.is_inf  = (field == 8'd255) && (mantissa == '0);
  o_num.is_nan  = (field == 8'd255) && (mantissa != '0);
  o_num.is_snan = (field == 8'd255) && (mantissa != '0) && !mantissa[22];

  if (field == 8'd0)
   begin
    o_num.mant  = moved;
    o_num.exp   = EXP_MIN - $signed({5'b0, zeros});
   end
  else
   begin
    o_num.mant  = {1'b1, mantissa};
    o_num.exp   = $signed({2'b0, field}) - 10'sd127;
   end
 end

endmodule
