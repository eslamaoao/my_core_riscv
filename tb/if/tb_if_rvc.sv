// -----------------------------------------------------------------------------
// File   : tb_if_rvc.sv
// Owner  : Eslam Ashraf
// Brief  : All 16-bit instructions, compared with the page
// Spec   : ID stage specification, section 12; IF stage specification, section 13
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_if_rvc;

logic [31:0] raw;
logic        is_compressed;
logic [31:0] instr;
logic        illegal;

if_rvc_expander dut
(
  .i_instr         (raw),
  .i_is_compressed (is_compressed),
  .o_instr         (instr),
  .o_illegal       (illegal)
);

initial
 begin
  string       path;
  int          file;
  static int          tests  = 0;
  static int          errors = 0;
  static int          legal  = 0;
  logic [31:0] want;
  logic [3:0]  want_illegal;

  if (!$value$plusargs("vectors=%s", path)) path = "build/unit/rvc.txt";
  file = $fopen(path, "r");
  if (file == 0) $fatal(1, "cannot open %s", path);

  is_compressed = 1'b1;
  while ($fscanf(file, "%h %h %h", raw, want, want_illegal) == 3)
   begin
    #1;
    tests++;
    if (!illegal) legal++;
    if ((instr !== want) || (illegal !== want_illegal[0]))
     begin
      errors++;
      if (errors <= 10) $display("MISMATCH  %h: want %h illegal %h, RTL %h illegal %h", raw[15:0], want, want_illegal, instr, illegal);
     end
   end

  // 32-bit instructions pass through
  is_compressed = 1'b0;
  for (int n = 0; n < 1000; n++)
   begin
    raw = $urandom;
    #1;
    tests++;
    if ((instr !== raw) || illegal) errors++;
   end

  $display("tb_if_rvc: %0d tests, %0d legal 16-bit instructions", tests, legal);
  $display("tb_if_rvc: %s, %0d errors", ((errors == 0) && (tests > 40000)) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
