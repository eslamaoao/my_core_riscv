// -----------------------------------------------------------------------------
// File   : id_imm_gen.sv
// Owner  : Eslam Ashraf
// Brief  : Immediate generator
// Spec   : ID stage specification, section 5
// -----------------------------------------------------------------------------
// The bits of an immediate are scattered over the instruction, and every format
// scatters them differently. All formats are built at the same time, and the
// decoder picks one with i_imm_sel.
//
// inst[31] is always the sign bit, so sign extension does not wait for the
// decoder. B and J immediates are even, so their bit 0 is always 0. The opcode,
// inst[6:0], is not part of any immediate, so it does not enter this block.
// -----------------------------------------------------------------------------

module id_imm_gen
  import id_pkg::*;
(
  input  logic [31:7] i_instr,
  input  imm_sel_e    i_imm_sel,
  output logic [31:0] o_imm
);

logic [31:0] imm_i;                    // OP-IMM, loads, JALR
logic [31:0] imm_s;                    // stores
logic [31:0] imm_b;                    // branches
logic [31:0] imm_u;                    // LUI, AUIPC
logic [31:0] imm_j;                    // JAL
logic [31:0] imm_z;                    // CSRRWI, CSRRSI, CSRRCI

assign imm_i = {{21{i_instr[31]}}, i_instr[30:20]};
assign imm_s = {{21{i_instr[31]}}, i_instr[30:25], i_instr[11:7]};
assign imm_b = {{20{i_instr[31]}}, i_instr[7], i_instr[30:25], i_instr[11:8], 1'b0};
assign imm_u = {i_instr[31:12], 12'b0};
assign imm_j = {{12{i_instr[31]}}, i_instr[19:12], i_instr[20], i_instr[30:21], 1'b0};
assign imm_z = {27'b0, i_instr[19:15]};

always_comb
 begin
  unique case (i_imm_sel)
   IMM_I   : o_imm = imm_i;
   IMM_S   : o_imm = imm_s;
   IMM_B   : o_imm = imm_b;
   IMM_U   : o_imm = imm_u;
   IMM_J   : o_imm = imm_j;
   IMM_Z   : o_imm = imm_z;
   default : o_imm = 32'b0;            // IMM_NONE
  endcase
 end

endmodule
