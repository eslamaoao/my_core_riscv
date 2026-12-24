// -----------------------------------------------------------------------------
// File   : tb_if_icache.sv
// Owner  : Eslam Ashraf
// Brief  : Instruction cache with random requests, kills, flash errors and bit errors
// Spec   : IF stage specification, section 10
// -----------------------------------------------------------------------------
// The core explorer has no bit errors in the cache and no errors from the flash. They
// are tested here, and also which of two lines is replaced. Every request that is not killed must get exactly one answer, in the
// right order, with the right word. A wrong bit in the cache must never come out: the
// line has to come again from the flash.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_if_icache;

logic        clk   = 1'b0;
logic        rst_n = 1'b0;
logic        req   = 1'b0;
logic [31:0] addr  = '0;
logic        kill  = 1'b0;
logic        gnt;
logic        rvalid;
logic [31:0] rdata;
logic        err;
logic        busy;
logic        invalidate = 1'b0;
logic        refill_req;
logic [31:0] refill_addr;
logic        refill_gnt    = 1'b0;
logic        refill_rvalid = 1'b0;
logic [31:0] refill_rdata  = '0;
logic        refill_err    = 1'b0;

always #5 clk = !clk;

if_icache dut
(
  .i_clk           (clk),
  .i_rst_n         (rst_n),
  .i_req           (req),
  .i_addr          (addr),
  .i_kill          (kill),
  .o_gnt           (gnt),
  .o_rvalid        (rvalid),
  .o_rdata         (rdata),
  .o_err           (err),
  .o_busy          (busy),
  .i_invalidate    (invalidate),
  .o_refill_req    (refill_req),
  .o_refill_addr   (refill_addr),
  .i_refill_gnt    (refill_gnt),
  .i_refill_rvalid (refill_rvalid),
  .i_refill_rdata  (refill_rdata),
  .i_refill_err    (refill_err)
);

// What the flash holds. It changes at every FENCE.I, like code that is written anew.
int version = 0;

function automatic logic [31:0] flash (input logic [31:0] a);
 flash = (a * 32'h9E37_79B1) ^ (version * 32'h0101_0101) ^ {a[15:0], a[31:16]};
endfunction

int          errors   = 0;
int          answers  = 0;
int          hits     = 0;
int          refills  = 0;
int          repaired = 0;             // bit errors that were put into the cache
logic        calm = 1'b1;              // no errors from the flash in this part
logic        line_bad;                 // the flash reported an error for the last line
logic [31:0] open [$];                 // accepted requests, oldest first

task automatic check (input logic ok, input string what);
 if (ok !== 1'b1)
  begin
   errors++;
   if (errors <= 20) $display("ERROR  %s, at %0t", what, $time);
  end
endtask

// -----------------------------------------------------------------------------
// The flash controller: grants after a while, then sends 8 words with gaps
// -----------------------------------------------------------------------------

initial
 begin
  logic [31:0] line;
  int          bad_word;

  forever
   begin
    @(posedge clk);
    #1;
    if (refill_req)
     begin
      repeat ($urandom_range(3)) @(posedge clk);
      #1 refill_gnt = 1'b1;
      line     = refill_addr;
      bad_word = (!calm && ($urandom_range(15) == 0)) ? $urandom_range(7) : -1;
      line_bad = (bad_word >= 0);
      refills++;
      check(line[4:0] == 5'd0, "a line starts at a multiple of 32 bytes");
      @(posedge clk);
      #1 refill_gnt = 1'b0;

      for (int i = 0; i < 8; i++)
       begin
        repeat ($urandom_range(2)) @(posedge clk);
        #1;
        refill_rvalid = 1'b1;
        refill_rdata  = (i == bad_word) ? ~flash(line + 4*i) : flash(line + 4*i);
        refill_err    = (i == bad_word);
        @(posedge clk);
        #1;
        refill_rvalid = 1'b0;
        refill_err    = 1'b0;
       end
     end
   end
 end

// Turns one bit of a stored word or tag around, if it is not wrong already
task automatic damage ();
 int way;
 int place;

 way   = $urandom_range(1);
 place = $urandom_range(511);

 if ($urandom_range(1) == 1)
  begin
   if ((way == 0) && !(^dut.g_way[0].u_data.mem[place])) dut.g_way[0].u_data.mem[place][$urandom_range(32)] ^= 1'b1;
   if ((way == 1) && !(^dut.g_way[1].u_data.mem[place])) dut.g_way[1].u_data.mem[place][$urandom_range(32)] ^= 1'b1;
  end
 else
  begin
   place = place % 64;
   if ((way == 0) && !(^dut.g_way[0].u_tag.mem[place])) dut.g_way[0].u_tag.mem[place][$urandom_range(21)] ^= 1'b1;
   if ((way == 1) && !(^dut.g_way[1].u_tag.mem[place])) dut.g_way[1].u_tag.mem[place][$urandom_range(21)] ^= 1'b1;
  end
 repaired++;
endtask

// -----------------------------------------------------------------------------
// The request side
// -----------------------------------------------------------------------------

// Reads one word. was_hit = the answer came in the next cycle.
task automatic read (input logic [31:0] a, output logic was_hit);
 int cycles;

 req    = 1'b1;
 addr   = a;
 cycles = 0;
 #1;
 while (!gnt)
  begin
   @(posedge clk);
   #2;
  end
 @(posedge clk);
 #1 req = 1'b0;
 #1;
 while (!rvalid)
  begin
   @(posedge clk);
   #2;
   cycles++;
  end
 was_hit = (cycles == 0);
 check(rdata === flash(a), "word of a calm read");
 @(posedge clk);
 #1;
endtask

initial
 begin
  logic [31:0] want;
  logic        was_open;
  logic        hit;

  repeat (2) @(posedge clk);
  #1 rst_n = 1'b1;

  // Three lines of the same set, but only two places. The one that was not used for
  // longer must go.
  for (int set = 0; set < 64; set++)
   begin
    want = 32'h6000_0000 + 32 * set;
    read(want,           hit);  check(!hit, "line A is new");
    read(want + 'h0800,  hit);  check(!hit, "line B is new");
    read(want + 'h0004,  hit);  check( hit, "line A is there, and now B is older");
    read(want + 'h1000,  hit);  check(!hit, "line C is new and replaces B");
    read(want + 'h0008,  hit);  check( hit, "line A is still there");
    read(want + 'h100C,  hit);  check( hit, "line C is there");
    read(want + 'h0810,  hit);  check(!hit, "line B is gone");
    read(want + 'h0010,  hit);  check(!hit, "and now A is gone");
   end
  calm = 1'b0;

  for (int n = 0; n < 120000; n++)
   begin
    req        = ($urandom_range(9) != 0);
    kill       = ($urandom_range(39) == 0);
    invalidate = ($urandom_range(1500) == 0);
    if ($urandom_range(3) == 0) addr = 32'h6000_0000 + 4 * $urandom_range(40) + 32'h800 * $urandom_range(3);
    if ($urandom_range(60) == 0) damage();
    #3;

    // The answer of this cycle belongs to the oldest request
    was_open = (open.size() > 0);
    if (kill)
     begin
      open.delete();                   // an answer in this cycle does not count
     end
    else if (rvalid)
     begin
      check(was_open, "an answer needs a request");
      if (was_open)
       begin
        want = open.pop_front();
        answers++;
        if (!busy) hits++;
        if (err) check(busy && line_bad, "an error only comes from the flash");
        else     check(rdata === flash(want), $sformatf("word %h", want));
       end
     end

    if (req && gnt) open.push_back(addr);
    check(open.size() <= 1, "only one request is open");
    @(posedge clk);

    // New code in the flash. The cache must forget the old one, but a request that is
    // still open may give either. The core has killed it anyway.
    if (invalidate)
     begin
      #1;
      invalidate = 1'b0;
      kill       = 1'b1;
      req        = 1'b0;
      open.delete();
      while (busy) @(posedge clk);
      version++;
      invalidate = 1'b1;
      @(posedge clk);
      #1 invalidate = 1'b0;
     end
    #1;
   end

  $display("tb_if_icache: %0d answers, %0d hits, %0d lines from the flash, %0d bit errors", answers, hits, refills, repaired);
  $display("tb_if_icache: %s, %0d errors", ((errors == 0) && (hits > 1000) && (refills > 1000)) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
