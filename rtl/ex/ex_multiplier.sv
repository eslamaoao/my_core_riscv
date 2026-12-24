// -----------------------------------------------------------------------------
// File   : ex_multiplier.sv
// Owner  : Eslam Ashraf
// Brief  : MUL, MULH, MULHSU and MULHU, all in the same time
// Spec   : EX stage specification, section 4.2
// -----------------------------------------------------------------------------
// One signed 33 x 33 multiplier does all four. Bit 32 of an operand is its sign
// bit if the operand is signed, and 0 if it is unsigned.
//
//   MUL_LAT = 1   the result is there in the same cycle
//   MUL_LAT = 2   a register cuts the multiplier in two, for a faster clock
// -----------------------------------------------------------------------------

module ex_multiplier
  import core_pkg::*;
#(
  parameter int unsigned MUL_LAT = 1
)
(
  input  logic        i_clk,
  input  md_op_e      i_op,
  input  logic [31:0] i_a,
  input  logic [31:0] i_b,

  output logic [31:0] o_result
);

logic               a_signed;
logic               b_signed;
logic signed [32:0] a;
logic signed [32:0] b;
logic signed [65:0] product;           // full result
logic signed [65:0] product_out;       // after the register, if there is one

assign a_signed = (i_op != MD_MULHU);
assign b_signed = (i_op == MD_MUL) || (i_op == MD_MULH);

assign a        = {a_signed && i_a[31], i_a};
assign b        = {b_signed && i_b[31], i_b};
assign product  = a * b;

generate
  if (MUL_LAT == 1)
   begin : g_one_cycle
    assign product_out = product;
   end
  else
   begin : g_two_cycles
    always_ff @(posedge i_clk)
     begin
      product_out <= product;
     end
   end
endgenerate

assign o_result = (i_op == MD_MUL) ? product_out[31:0] : product_out[63:32];

endmodule
