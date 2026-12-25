// -----------------------------------------------------------------------------
// File   : apb_if.sv
// Owner  : Eslam Ashraf
// Brief  : APB port to the registers of the interrupt controller and the timer
// -----------------------------------------------------------------------------
// Normally the core reaches these registers itself, over the bus and a bridge. With
// "take_over" = 1 the UVM agent uses the port instead, to test every register.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

interface apb_if (input logic clk, input logic rst_n);

logic        take_over = 1'b0;
logic        psel_clic  = 1'b0;
logic        psel_timer = 1'b0;
logic        penable = 1'b0;
logic        pwrite  = 1'b0;
logic [7:0]  paddr   = '0;
logic [3:0]  pstrb   = '0;
logic [31:0] pwdata  = '0;
logic [31:0] prdata;
logic        pready;

clocking driver_cb @(posedge clk);
 input  #1step prdata, pready;
 output #1     psel_clic, psel_timer, penable, pwrite, paddr, pstrb, pwdata;
endclocking

endinterface
