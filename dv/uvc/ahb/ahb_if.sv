// -----------------------------------------------------------------------------
// File   : ahb_if.sv
// Owner  : Eslam Ashraf
// Brief  : AHB-Lite bus. The design is the master, UVM plays the devices.
// -----------------------------------------------------------------------------
// There can be a second device on the bus that is not made by UVM. So there are two ready
// signals: hreadyout is the one of the UVM device, hready is the one that everybody sees.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

interface ahb_if (input logic clk, input logic rst_n, input int cycle);

// From the master
logic [31:0] haddr;
logic [1:0]  htrans;
logic        hwrite;
logic [2:0]  hsize;
logic [2:0]  hburst;
logic [3:0]  hprot;
logic        hmastlock;
logic [31:0] hwdata;

// From the UVM device
logic        hreadyout = 1'b1;
logic        hrespout  = 1'b0;
logic [31:0] hrdataout = '0;

// On the bus
logic        hready;
logic        hresp;
logic [31:0] hrdata;

clocking slave_cb @(posedge clk);
 input  #1step haddr, htrans, hwrite, hsize, hprot, hmastlock, hwdata, hready, cycle;
 output #1     hreadyout, hrespout, hrdataout;
endclocking

clocking monitor_cb @(posedge clk);
 input #1step haddr, htrans, hwrite, hsize, hburst, hprot, hmastlock, hwdata, hready, hresp, hrdata, cycle;
endclocking

endinterface
