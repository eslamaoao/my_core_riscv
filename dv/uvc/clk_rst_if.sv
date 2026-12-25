// -----------------------------------------------------------------------------
// File   : clk_rst_if.sv
// Owner  : Eslam Ashraf
// Brief  : Clock and reset for the design and for all UVM components
// -----------------------------------------------------------------------------
// One clock cycle, as everybody in this environment sees it:
//
//            |<------------ cycle N ----------->|
//        ____                 _________________
//   clk  __|  \_______________|                 \____
//          ^  ^               ^                  ^
//          |  |               |                  +-- drivers and monitors read cycle N here
//          |  |               +-- the probe reads all signals of the core
//          |  +-- 1 ns after the edge: drivers change their outputs
//          +-- rising edge, cycle N begins
//
// "cycle" counts from the end of the reset, like the page does. It is 0 in the first cycle.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

interface clk_rst_if;

logic clk   = 1'b1;
logic rst_n = 1'b0;
int   cycle = 0;

always #5 clk = !clk;

always @(posedge clk or negedge rst_n)
 begin
  if (!rst_n) cycle <= 0;
  else        cycle <= cycle + 1;
 end

// The reset may start at any time, also in the middle of a cycle.
task automatic start_reset ();
 rst_n = 1'b0;
endtask

// It ends just after a clock edge. The cycle that begins then is cycle 0.
task automatic end_reset ();
 repeat (3) @(posedge clk);
 #1 rst_n = 1'b1;
endtask

endinterface
