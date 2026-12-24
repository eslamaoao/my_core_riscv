// -----------------------------------------------------------------------------
// File   : tb_ex_muldiv.sv
// Owner  : Eslam Ashraf
// Brief  : Multiplier and divider against the operators of the simulator
// Spec   : EX stage specification, section 12
// -----------------------------------------------------------------------------
// All eight instructions with corner values and random numbers. The divider must give
// its result after exactly 33 cycles, whatever the numbers are.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_ex_muldiv;

import core_pkg::*;

logic        clk = 1'b0;
md_op_e      op;
logic [31:0] a;
logic [31:0] b;
logic        load = 1'b0;
logic        step = 1'b0;
logic [31:0] mul_1;                    // MUL_LAT = 1
logic [31:0] mul_2;                    // MUL_LAT = 2
logic [31:0] quotient;

always #5 clk = !clk;

ex_multiplier #(.MUL_LAT(1)) u_mul_1 (.i_clk (clk), .i_op (op), .i_a (a), .i_b (b), .o_result (mul_1));
ex_multiplier #(.MUL_LAT(2)) u_mul_2 (.i_clk (clk), .i_op (op), .i_a (a), .i_b (b), .o_result (mul_2));

ex_divider u_div
(
  .i_clk    (clk),
  .i_op     (op),
  .i_a      (a),
  .i_b      (b),
  .i_load   (load),
  .i_step   (step),
  .o_result (quotient)
);

// The rules of the RISC-V M extension
function automatic logic [31:0] reference (input md_op_e f, input logic [31:0] x, input logic [31:0] y);
 longint signed   sx;
 longint signed   sy;
 longint unsigned ux;
 longint unsigned uy;
 logic [63:0]     p_ss;                // products: both signed, signed x unsigned, both unsigned
 logic [63:0]     p_su;
 logic [63:0]     p_uu;

 sx   = longint'($signed(x));
 sy   = longint'($signed(y));
 ux   = {32'd0, x};
 uy   = {32'd0, y};
 p_ss = sx * sy;
 p_su = sx * $signed(uy);
 p_uu = ux * uy;

 case (f)
  MD_MUL    : reference = p_ss[31:0];
  MD_MULH   : reference = p_ss[63:32];
  MD_MULHSU : reference = p_su[63:32];
  MD_MULHU  : reference = p_uu[63:32];
  MD_DIV    : reference = (y == 0) ? 32'hFFFF_FFFF : 32'(sx / sy);
  MD_DIVU   : reference = (y == 0) ? 32'hFFFF_FFFF : 32'(ux / uy);
  MD_REM    : reference = (y == 0) ? x             : 32'(sx % sy);
  default   : reference = (y == 0) ? x             : 32'(ux % uy);
 endcase
endfunction

function automatic logic [31:0] operand ();
 case ($urandom_range(9))
  0       : operand = 32'h0000_0000;
  1       : operand = 32'h0000_0001;
  2       : operand = 32'hFFFF_FFFF;
  3       : operand = 32'h8000_0000;
  4       : operand = 32'h7FFF_FFFF;
  5       : operand = $urandom_range(20);
  6       : operand = -$urandom_range(20);
  7       : operand = $urandom >> $urandom_range(31);
  default : operand = $urandom;
 endcase
endfunction

initial
 begin
  static int          errors = 0;
  static int          tests  = 0;
  logic [31:0] want;

  for (int n = 0; n < 24000; n++)
   begin
    op   = md_op_e'(n % 8);
    a    = operand();
    b    = operand();
    want = reference(op, a, b);
    tests++;

    if (op < MD_DIV)
     begin
      #1;
      if (mul_1 !== want)
       begin
        errors++;
        if (errors < 10) $display("ERROR  %s %h %h: want %h, RTL %h", op.name(), a, b, want, mul_1);
       end
      @(negedge clk);
      @(negedge clk);
      if (mul_2 !== want) errors++;
     end
    else
     begin
      load = 1'b1;                     // cycle 1
      @(negedge clk);
      load = 1'b0;
      step = 1'b1;                     // cycles 2 to 32
      repeat (31) @(negedge clk);
      step = 1'b0;                     // cycle 33
      #1;
      if (quotient !== want)
       begin
        errors++;
        if (errors < 10) $display("ERROR  %s %h %h: want %h, RTL %h", op.name(), a, b, want, quotient);
       end
      @(negedge clk);
      if (quotient !== want) errors++;                     // it stays while EX waits
     end
   end

  $display("tb_ex_muldiv: %0d operations", tests);
  $display("tb_ex_muldiv: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
