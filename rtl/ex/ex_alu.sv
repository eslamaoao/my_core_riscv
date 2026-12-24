// -----------------------------------------------------------------------------
// File   : ex_alu.sv
// Owner  : Eslam Ashraf
// Brief  : ALU: add, subtract, shift, compare and logic operations, in one cycle
// Spec   : EX stage specification, section 4.1
// -----------------------------------------------------------------------------

module ex_alu
  import core_pkg::*;
(
  input  alu_op_e     i_op,
  input  logic [31:0] i_a,
  input  logic [31:0] i_b,

  output logic [31:0] o_result
);

logic [4:0] shamt;                     // shift amount

assign shamt = i_b[4:0];

always_comb
 begin
  unique case (i_op)
   ALU_ADD    : o_result = i_a + i_b;
   ALU_SUB    : o_result = i_a - i_b;
   ALU_SLL    : o_result = i_a << shamt;
   ALU_SLT    : o_result = {31'b0, $signed(i_a) < $signed(i_b)};
   ALU_SLTU   : o_result = {31'b0, i_a < i_b};
   ALU_XOR    : o_result = i_a ^ i_b;
   ALU_SRL    : o_result = i_a >> shamt;
   ALU_SRA    : o_result = $signed(i_a) >>> shamt;
   ALU_OR     : o_result = i_a | i_b;
   ALU_AND    : o_result = i_a & i_b;
   ALU_PASS_A : o_result = i_a;
   ALU_PASS_B : o_result = i_b;
   default    : o_result = 32'b0;
  endcase
 end

endmodule
