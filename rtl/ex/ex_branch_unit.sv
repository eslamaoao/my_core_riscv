// -----------------------------------------------------------------------------
// File   : ex_branch_unit.sv
// Owner  : Eslam Ashraf
// Brief  : Is the branch or jump taken, and where does it go?
// Spec   : EX stage specification, section 5.1
// -----------------------------------------------------------------------------
// The answer goes to IF in the same cycle, so this is the start of one of the
// longest paths of the core. That is why the block has its own comparator and its
// own adder and does not wait for the ALU.
//
//   branch, JAL   target = PC  + immediate
//   JALR          target = rs1 + immediate, with bit 0 cleared
// -----------------------------------------------------------------------------

module ex_branch_unit
(
  input  logic        i_branch,
  input  logic        i_jal,
  input  logic        i_jalr,
  input  logic [2:0]  i_funct3,        // branch condition
  input  logic [31:0] i_pc,
  input  logic [31:0] i_rs1,
  input  logic [31:0] i_rs2,
  input  logic [31:0] i_imm,

  output logic        o_taken,
  output logic [31:0] o_target
);

logic        equal;
logic        less;                     // signed compare
logic        less_unsigned;
logic        condition;
logic [31:0] sum;

assign equal         = (i_rs1 == i_rs2);
assign less          = ($signed(i_rs1) < $signed(i_rs2));
assign less_unsigned = (i_rs1 < i_rs2);

always_comb
 begin
  unique case (i_funct3)
   3'b000  : condition =  equal;            // BEQ
   3'b001  : condition = !equal;            // BNE
   3'b100  : condition =  less;             // BLT
   3'b101  : condition = !less;             // BGE
   3'b110  : condition =  less_unsigned;    // BLTU
   3'b111  : condition = !less_unsigned;    // BGEU
   default : condition = 1'b0;              // ID never lets these through
  endcase
 end

assign o_taken  = i_jal || i_jalr || (i_branch && condition);

assign sum      = (i_jalr ? i_rs1 : i_pc) + i_imm;
assign o_target = {sum[31:1], sum[0] && !i_jalr};

endmodule
