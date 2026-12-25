// -----------------------------------------------------------------------------
// File   : irq_if.sv
// Owner  : Eslam Ashraf
// Brief  : The 64 interrupt lines
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

interface irq_if (input logic clk, input logic rst_n, input int cycle);

logic [63:0] lines = '0;

clocking driver_cb @(posedge clk);
 output #1 lines;
endclocking

clocking monitor_cb @(posedge clk);
 input #1step lines, cycle;
endclocking

endinterface
