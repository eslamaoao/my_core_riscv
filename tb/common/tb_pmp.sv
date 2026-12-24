// -----------------------------------------------------------------------------
// File   : tb_pmp.sv
// Owner  : Eslam Ashraf
// Brief  : Compares pmp_checker with the page, for random regions and addresses
// Spec   : IF stage specification, section 7
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_pmp;

import core_pkg::*;

logic [31:0] addr;
logic [3:0]  mode;
logic [3:0]  need_r;
logic [3:0]  need_w;
logic [3:0]  need_x;
pmp_t        pmp;
logic        allow;

pmp_checker dut
(
  .i_addr      (addr),
  .i_priv_mode (priv_mode_e'(mode[1:0])),
  .i_pmp       (pmp),
  .i_read      (need_r[0]),
  .i_write     (need_w[0]),
  .i_exec      (need_x[0]),
  .o_allow     (allow)
);

initial
 begin
  string       path;
  int          file;
  int          n;
  static int          tests   = 0;
  static int          errors  = 0;
  static int          allowed = 0;
  logic [31:0] cfg0;
  logic [31:0] cfg1;
  logic [3:0]  want;

  if (!$value$plusargs("vectors=%s", path)) path = "build/unit/pmp.txt";
  file = $fopen(path, "r");
  if (file == 0) $fatal(1, "cannot open %s", path);

  while ($fscanf(file, "%h %h %h %h %h %h %h", addr, mode, need_r, need_w, need_x, cfg0, cfg1) == 7)
   begin
    pmp.cfg = {cfg1, cfg0};
    for (int i = 0; i < 8; i++) n = $fscanf(file, "%h", pmp.addr[i]);
    n = $fscanf(file, "%h", want);
    #1;
    tests++;
    if (allow) allowed++;
    if (allow !== want[0])
     begin
      errors++;
      if (errors <= 10) $display("MISMATCH  address %h, mode %h, want %h, RTL %h", addr, mode, want, allow);
     end
   end

  $display("tb_pmp: %0d tests, %0d of them allowed", tests, allowed);
  $display("tb_pmp: %s, %0d errors", ((errors == 0) && (tests > 0)) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
