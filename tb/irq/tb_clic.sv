// -----------------------------------------------------------------------------
// File   : tb_clic.sv
// Owner  : Eslam Ashraf
// Brief  : Interrupt controller with random settings and lines
// Spec   : WB stage specification, section 2.3
// -----------------------------------------------------------------------------
// A simple model in the testbench looks at all 64 sources one after the other. The
// tournament in the RTL must find the same interrupt in every cycle.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_clic;

import wb_pkg::*;

logic        clk     = 1'b0;
logic        rst_n   = 1'b0;
logic [63:0] lines   = '0;
logic        timer   = 1'b0;
logic [7:0]  threshold = '0;
logic [7:0]  active  = '0;
logic        above;
irq_t        irq;
logic        ack     = 1'b0;
logic [5:0]  ack_id  = '0;
logic        psel    = 1'b0;
logic        penable = 1'b0;
logic        pwrite  = 1'b0;
logic [7:0]  paddr   = '0;
logic [3:0]  pstrb   = '0;
logic [31:0] pwdata  = '0;
logic [31:0] prdata;
logic        pready;

always #5 clk = !clk;

clic dut
(
  .i_clk       (clk),
  .i_rst_n     (rst_n),
  .i_lines     (lines),
  .i_timer     (timer),
  .i_threshold (threshold),
  .i_active    (active),
  .o_above     (above),
  .o_irq       (irq),
  .i_ack       (ack),
  .i_ack_id    (ack_id),
  .i_psel      (psel),
  .i_penable   (penable),
  .i_pwrite    (pwrite),
  .i_paddr     (paddr),
  .i_pstrb     (pstrb),
  .i_pwdata    (pwdata),
  .o_prdata    (prdata),
  .o_pready    (pready)
);

// The model
logic [7:0]  level   [0:63];
logic        edge_on [0:63];
logic        shv     [0:63];
logic        ie      [0:63];
logic        waiting [0:63];           // an edge that is not taken yet
logic [63:0] seen_1  = '0;             // the lines one, two and three cycles ago
logic [63:0] seen_2  = '0;
logic [63:0] seen_3  = '0;

int          errors  = 0;
int          offered = 0;

function automatic logic is_pending (input int i);
 if (i == 7)          is_pending = timer;
 else if (edge_on[i]) is_pending = waiting[i] || (seen_2[i] && !seen_3[i]);
 else                 is_pending = seen_2[i];
endfunction

task automatic check (input logic ok, input string what);
 if (ok !== 1'b1)
  begin
   errors++;
   if (errors <= 20) $display("ERROR  %s, at %0t", what, $time);
  end
endtask

initial
 begin
  int          best;
  int          id;
  logic [31:0] value;
  logic        now [0:63];

  for (int i = 0; i < 64; i++)
   begin
    level[i]   = 8'd0;
    edge_on[i] = 1'b0;
    shv[i]     = 1'b0;
    ie[i]      = 1'b0;
    waiting[i] = 1'b0;
   end
  repeat (4) @(posedge clk);
  #1 rst_n = 1'b1;

  for (int n = 0; n < 60000; n++)
   begin
    // Something new in every cycle
    if ($urandom_range(3) == 0) lines[$urandom_range(63)] ^= 1'b1;
    if ($urandom_range(9) == 0) timer = $urandom_range(1);

    psel    = ($urandom_range(1) == 0);
    penable = psel;
    pwrite  = $urandom_range(1);
    id      = $urandom_range(63);
    paddr   = 4 * id;
    pstrb   = $urandom;
    pwdata  = $urandom;
    if ($urandom_range(1)) pwdata[31:24] = $urandom_range(3);              // equal levels
    threshold = ($urandom_range(1) == 1) ? 8'(irq.level) : 8'($urandom);
    active    = ($urandom_range(1) == 1) ? 8'(irq.level) : 8'($urandom);
    if ($urandom_range(2) == 0) threshold = 8'd0;
    if ($urandom_range(2) == 0) active    = 8'd0;
    #2;

    // Compare
    best = -1;
    for (int i = 0; i < 64; i++)
     begin
      now[i] = is_pending(i);
      if (now[i] && ie[i] && (level[i] != 0) && ((best < 0) || (level[i] >= level[best]))) best = i;
     end
    check(irq.valid == (best >= 0), "is there an interrupt?");
    if (best >= 0)
     begin
      offered++;
      check((irq.id == best) && (irq.level == level[best]) && (irq.shv == shv[best]), "the most urgent one");
     end
    check(above == ((best >= 0) && (level[(best >= 0) ? best : 0] > threshold) &&
                    (level[(best >= 0) ? best : 0] > active)), "above both limits?");
    check(prdata == {level[id], 6'd0, edge_on[id], shv[id], 7'd0, ie[id], 7'd0, now[id]}, "register");

    ack    = irq.valid && ($urandom_range(7) == 0);
    ack_id = irq.id;
    @(posedge clk);

    // What the clock edge does
    for (int i = 0; i < 64; i++) if (seen_2[i] && !seen_3[i]) waiting[i] = 1'b1;
    if (psel && penable && pwrite)
     begin
      if (pstrb[0]) waiting[id] = pwdata[0];
      if (pstrb[1]) ie[id]      = pwdata[8];
      if (pstrb[2]) shv[id]     = pwdata[16];
      if (pstrb[2]) edge_on[id] = pwdata[17];
      if (pstrb[3]) level[id]   = pwdata[31:24];
     end
    if (ack) waiting[ack_id] = 1'b0;
    seen_3 = seen_2;
    seen_2 = seen_1;
    seen_1 = lines;
    #1;
   end

  $display("tb_clic: 60000 cycles, an interrupt was offered in %0d of them", offered);
  $display("tb_clic: %s, %0d errors", ((errors == 0) && (offered > 1000)) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
