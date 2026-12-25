// -----------------------------------------------------------------------------
// File   : flash_if.sv
// Owner  : Eslam Ashraf
// Brief  : The port over which the instruction cache gets lines of 8 words from the flash
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

interface flash_if (input logic clk, input logic rst_n, input int cycle);

logic        request;                  // from the cache
logic [31:0] address;                  // start of the line, a multiple of 32
logic        grant = 1'b1;
logic        valid = 1'b0;             // there is a word
logic [31:0] data  = '0;
logic        error = 1'b0;

clocking driver_cb @(posedge clk);
 input  #1step request, address, cycle;
 output #1     grant, valid, data, error;
endclocking

endinterface
