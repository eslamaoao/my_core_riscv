// -----------------------------------------------------------------------------
// File   : lsu_amo_alu.sv
// Owner  : Eslam Ashraf
// Brief  : Calculates what an atomic operation writes back
// Spec   : MEM stage specification, section 4.6
// -----------------------------------------------------------------------------

module lsu_amo_alu
  import core_pkg::*;
(
  input  amo_op_e     i_op,
  input  logic [31:0] i_old,           // value in memory
  input  logic [31:0] i_rs2,
  output logic [31:0] o_new
);

logic less;                            // old < rs2, signed
logic less_unsigned;

assign less          = ($signed(i_old) < $signed(i_rs2));
assign less_unsigned = (i_old < i_rs2);

always_comb
 begin
  unique case (i_op)
   AMO_ADD  : o_new = i_old + i_rs2;
   AMO_XOR  : o_new = i_old ^ i_rs2;
   AMO_AND  : o_new = i_old & i_rs2;
   AMO_OR   : o_new = i_old | i_rs2;
   AMO_MIN  : o_new = less          ? i_old : i_rs2;
   AMO_MAX  : o_new = less          ? i_rs2 : i_old;
   AMO_MINU : o_new = less_unsigned ? i_old : i_rs2;
   AMO_MAXU : o_new = less_unsigned ? i_rs2 : i_old;
   default  : o_new = i_rs2;                               // AMO_SWAP
  endcase
 end

endmodule
