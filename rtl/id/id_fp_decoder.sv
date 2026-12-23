// -----------------------------------------------------------------------------
// File   : id_fp_decoder.sv
// Owner  : Eslam Ashraf
// Brief  : Instruction table of the 22 Zfinx (single-precision float) instructions
// Spec   : ID stage specification, sections 3.4 and 4.7
// -----------------------------------------------------------------------------
// One row per instruction: the encoding on the left, what it needs on the right.
// An encoding without a row gives known = 0, and the instruction is illegal.
//
// With Zfinx the floats live in the x registers, so there are no float loads,
// stores or moves: FLW, FSW, FMV.X.W and FMV.W.X have no row here.
// -----------------------------------------------------------------------------

module id_fp_decoder
  import core_pkg::*, id_pkg::*;
(
  input  logic [31:0] i_instr,
  output fp_row_t     o_row
);

// '?' means any value. Where funct3 is '???', it is the rounding mode.

always_comb
 begin
  //    funct7   rs2   rs1  f3   rd   opcode            known operation    rs2   rs3   rm
  unique casez (i_instr)

   // Arithmetic
   32'b0000000_?????_?????_???_?????_1010011 : o_row = '{1'b1, FP_ADD,      1'b1, 1'b0, 1'b1};  // FADD.S
   32'b0000100_?????_?????_???_?????_1010011 : o_row = '{1'b1, FP_SUB,      1'b1, 1'b0, 1'b1};  // FSUB.S
   32'b0001000_?????_?????_???_?????_1010011 : o_row = '{1'b1, FP_MUL,      1'b1, 1'b0, 1'b1};  // FMUL.S
   32'b0001100_?????_?????_???_?????_1010011 : o_row = '{1'b1, FP_DIV,      1'b1, 1'b0, 1'b1};  // FDIV.S
   32'b0101100_00000_?????_???_?????_1010011 : o_row = '{1'b1, FP_SQRT,     1'b0, 1'b0, 1'b1};  // FSQRT.S

   // Sign injection, minimum and maximum
   32'b0010000_?????_?????_000_?????_1010011 : o_row = '{1'b1, FP_SGNJ,     1'b1, 1'b0, 1'b0};  // FSGNJ.S
   32'b0010000_?????_?????_001_?????_1010011 : o_row = '{1'b1, FP_SGNJN,    1'b1, 1'b0, 1'b0};  // FSGNJN.S
   32'b0010000_?????_?????_010_?????_1010011 : o_row = '{1'b1, FP_SGNJX,    1'b1, 1'b0, 1'b0};  // FSGNJX.S
   32'b0010100_?????_?????_000_?????_1010011 : o_row = '{1'b1, FP_MIN,      1'b1, 1'b0, 1'b0};  // FMIN.S
   32'b0010100_?????_?????_001_?????_1010011 : o_row = '{1'b1, FP_MAX,      1'b1, 1'b0, 1'b0};  // FMAX.S

   // Conversion. The rs2 field picks signed (0) or unsigned (1).
   32'b1100000_00000_?????_???_?????_1010011 : o_row = '{1'b1, FP_CVT_W_S,  1'b0, 1'b0, 1'b1};  // FCVT.W.S
   32'b1100000_00001_?????_???_?????_1010011 : o_row = '{1'b1, FP_CVT_WU_S, 1'b0, 1'b0, 1'b1};  // FCVT.WU.S
   32'b1101000_00000_?????_???_?????_1010011 : o_row = '{1'b1, FP_CVT_S_W,  1'b0, 1'b0, 1'b1};  // FCVT.S.W
   32'b1101000_00001_?????_???_?????_1010011 : o_row = '{1'b1, FP_CVT_S_WU, 1'b0, 1'b0, 1'b1};  // FCVT.S.WU

   // Comparison and classification
   32'b1010000_?????_?????_010_?????_1010011 : o_row = '{1'b1, FP_EQ,       1'b1, 1'b0, 1'b0};  // FEQ.S
   32'b1010000_?????_?????_001_?????_1010011 : o_row = '{1'b1, FP_LT,       1'b1, 1'b0, 1'b0};  // FLT.S
   32'b1010000_?????_?????_000_?????_1010011 : o_row = '{1'b1, FP_LE,       1'b1, 1'b0, 1'b0};  // FLE.S
   32'b1110000_00000_?????_001_?????_1010011 : o_row = '{1'b1, FP_CLASS,    1'b0, 1'b0, 1'b0};  // FCLASS.S

   // Fused multiply-add. The upper five bits of funct7 are the third register, rs3.
   32'b?????00_?????_?????_???_?????_1000011 : o_row = '{1'b1, FP_MADD,     1'b1, 1'b1, 1'b1};  // FMADD.S
   32'b?????00_?????_?????_???_?????_1000111 : o_row = '{1'b1, FP_MSUB,     1'b1, 1'b1, 1'b1};  // FMSUB.S
   32'b?????00_?????_?????_???_?????_1001011 : o_row = '{1'b1, FP_NMSUB,    1'b1, 1'b1, 1'b1};  // FNMSUB.S
   32'b?????00_?????_?????_???_?????_1001111 : o_row = '{1'b1, FP_NMADD,    1'b1, 1'b1, 1'b1};  // FNMADD.S

   default                                   : o_row = '{1'b0, FP_ADD,      1'b0, 1'b0, 1'b0};  // not Zfinx
  endcase
 end

endmodule
