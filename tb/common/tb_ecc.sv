// -----------------------------------------------------------------------------
// File   : tb_ecc.sv
// Owner  : Eslam Ashraf
// Brief  : Every 1-bit and every 2-bit error of a stored word, and the memory around it
// Spec   : MEM stage specification, sections 2.2 and 9.4
// -----------------------------------------------------------------------------
//   Part 1   the code: 40 words x (39 single + 741 double errors)
//   Part 2   tcm_ram: errors in the array, reads, stores of 1 to 4 bytes, and the
//            reports to the safety island
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_ecc;

import ecc_pkg::*;

logic        clk   = 1'b0;
logic        rst_n = 1'b0;
logic        req   = 1'b0;
logic        we;
logic [3:0]  be;
logic [5:0]  addr;
logic [31:0] wdata;
logic        gnt;
logic        write_gnt;
logic        rvalid;
logic [31:0] rdata;
logic        err;
logic        corrected;
logic        failed;
logic [5:0]  error_addr;

int          errors    = 0;
int          tests     = 0;
int          reports_1 = 0;            // pulses of o_corrected and o_failed
int          reports_2 = 0;

always #5 clk = !clk;

assign gnt = !we || write_gnt;

tcm_ram #(.WORDS(64)) dut
(
  .i_clk        (clk),
  .i_rst_n      (rst_n),
  .i_read       (req && !we),
  .i_write      (req &&  we),
  .i_be         (be),
  .i_addr       (addr),
  .i_wdata      (wdata),
  .o_write_gnt  (write_gnt),
  .o_rvalid     (rvalid),
  .o_rdata      (rdata),
  .o_err        (err),
  .o_corrected  (corrected),
  .o_failed     (failed),
  .o_error_addr (error_addr)
);

always @(negedge clk)
 begin
  if (corrected) reports_1++;
  if (failed)    reports_2++;
  if ((corrected || failed) && (error_addr !== addr)) check(1'b0, "address of the report");
 end

task automatic check (input logic ok, input string what);
 tests++;
 if (ok !== 1'b1)
  begin
   errors++;
   if (errors <= 20) $display("ERROR  %s, at %0t", what, $time);
  end
endtask

// One access, from the request to the answer. cycles = until it is taken.
task automatic access (input logic is_write, input logic [3:0] bytes, input logic [31:0] data, output int cycles);
 req    = 1'b1;
 we     = is_write;
 be     = bytes;
 wdata  = data;
 cycles = 1;
 #1;
 while (!gnt)
  begin
   @(posedge clk);
   #1;
   cycles++;
  end
 @(posedge clk);
 #1;
 req = 1'b0;
 check(rvalid, "answer one cycle after the request is taken");
endtask

initial
 begin
  logic [31:0] data;
  logic [31:0] want;
  logic [38:0] code;
  logic [38:0] mask;
  ecc_result_t result;
  int          number;                 // of wrong bits
  int          cycles;
  int          first;

  // Part 1
  for (int n = 0; n < 40; n++)
   begin
    data   = (n == 0) ? 32'h0000_0000 : (n == 1) ? 32'hFFFF_FFFF : $urandom;
    code   = ecc_encode(data);
    result = ecc_decode(code);
    check((result.data == data) && !result.corrected && !result.failed, "no error");

    for (int i = 0; i < 39; i++)
     begin
      result = ecc_decode(code ^ (39'd1 << i));
      check((result.data == data) && result.corrected && !result.failed, "one wrong bit is repaired");

      for (int k = i+1; k < 39; k++)
       begin
        result = ecc_decode(code ^ (39'd1 << i) ^ (39'd1 << k));
        check(result.failed && !result.corrected, "two wrong bits are found");
       end
     end
   end

  // Part 2
  @(posedge clk);
  #1 rst_n = 1'b1;

  for (int n = 0; n < 3000; n++)
   begin
    addr   = $urandom;
    data   = $urandom;
    number = $urandom_range(2);
    first  = $urandom_range(38);
    mask   = '0;
    if (number > 0)  mask[first] = 1'b1;
    if (number == 2) mask[(first + 1 + $urandom_range(37)) % 39] = 1'b1;

    dut.u_ram.mem[addr] = ecc_encode(data) ^ mask;
    reports_1 = 0;
    reports_2 = 0;

    if (n % 2 == 0)
     begin
      access(1'b0, 4'b1111, 32'd0, cycles);
      check(err == (number == 2), "a read reports two wrong bits");
      check((number == 2) || (rdata == data), "a read gives repaired data");
      check(cycles == 1, "a read takes one cycle");
      @(negedge clk);
      check(reports_1 == ((number == 1) ? 1 : 0), "report of a repaired bit");
      check(reports_2 == ((number == 2) ? 1 : 0), "report of two wrong bits");
     end
    else
     begin
      access(1'b1, $urandom_range(15, 1), $urandom, cycles);
      want = data;
      for (int i = 0; i < 4; i++) if (be[i]) want[8*i +: 8] = wdata[8*i +: 8];

      check(cycles == ((be == 4'b1111) ? 1 : 2), "a store of some bytes takes two cycles");

      if ((be != 4'b1111) && (number == 2))
       begin
        check(err, "a store into a broken word fails");
        check(dut.u_ram.mem[addr] == (ecc_encode(data) ^ mask), "and does not change it");
       end
      else
       begin
        check(!err, "a store works");
        check(dut.u_ram.mem[addr] == ecc_encode(want), "the stored word is clean");
       end
     end
    @(posedge clk);
    #1;
   end

  $display("tb_ecc: %0d checks", tests);
  $display("tb_ecc: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
