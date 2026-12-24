// -----------------------------------------------------------------------------
// File   : tb_ex_fpu.sv
// Owner  : Eslam Ashraf
// Brief  : Compares the floating-point unit with exact arithmetic
// Spec   : EX stage specification, section 12
// -----------------------------------------------------------------------------
// fpu_ref.js writes the tests: all 22 instructions, all rounding modes, with
// special values, subnormal numbers, results that nearly cancel, and overflow.
// Every result and every flag must match.
//
// The unit is tested with 1, 2, 3 and 4 pipeline registers at the same time.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_ex_fpu;

import core_pkg::*;

logic        clk = 1'b0;
logic        en;
logic [5:0]  cycle;
fp_op_e      op;
fp_rm_e      rm;
logic [31:0] a;
logic [31:0] b;
logic [31:0] c;
logic [31:0] result [1:4];
fflags_t     flags  [1:4];

always #5 clk = !clk;

generate
  for (genvar lat = 1; lat <= 4; lat++)
   begin : g_fpu
    ex_fpu #(.ADDMUL_LAT(lat)) dut
    (
      .i_clk    (clk),
      .i_en     (en),
      .i_cycle  (cycle),
      .i_op     (op),
      .i_rm     (rm),
      .i_a      (a),
      .i_b      (b),
      .i_c      (c),
      .o_result (result[lat]),
      .o_flags  (flags[lat])
    );
   end
endgenerate

string       path;
int          file;
int          tests  = 0;
int          errors = 0;
logic [7:0]  op_code;
logic [3:0]  rm_code;
logic [31:0] want;
logic [7:0]  want_flags;
int          ready;                    // cycle in which the result must be there

initial
 begin
  if (!$value$plusargs("vectors=%s", path)) path = "build/ex/fpu.txt";
  file = $fopen(path, "r");
  if (file == 0) $fatal(1, "tb_ex_fpu: cannot open %s", path);

  en    = 1'b0;
  cycle = '0;
  @(negedge clk);

  while ($fscanf(file, "%h %h %h %h %h %h %h", op_code, rm_code, a, b, c, want, want_flags) == 7)
   begin
    op    = fp_op_e'(op_code[4:0]);
    rm    = fp_rm_e'(rm_code[2:0]);
    en    = 1'b1;
    cycle = '0;
    tests++;

    for (int lat = 1; lat <= 4; lat++)
     begin
      // Divide and square root need 17 cycles, the others lat + 1
      ready = ((op == FP_DIV) || (op == FP_SQRT)) ? 16 : lat;

      while (cycle < ready)
       begin
        @(negedge clk);
        cycle++;
       end
      #1;

      if ((result[lat] !== want) || (flags[lat] !== want_flags[4:0]))
       begin
        errors++;
        if (errors <= 20)
         begin
          $display("MISMATCH  LAT=%0d  %s rm=%0d  a=%h b=%h c=%h  want %h flags %b  RTL %h flags %b",
                   lat, op.name(), rm, a, b, c, want, want_flags[4:0], result[lat], flags[lat]);
         end
       end
     end
    @(negedge clk);
   end

  $display("tb_ex_fpu: %0d tests with 1, 2, 3 and 4 pipeline registers", tests);
  if ((errors == 0) && (tests > 0)) $display("tb_ex_fpu: PASSED, 0 errors");
  else                              $display("tb_ex_fpu: FAILED, %0d errors", errors);
  $finish;
 end

endmodule
