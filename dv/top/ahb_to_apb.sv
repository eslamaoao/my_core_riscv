// -----------------------------------------------------------------------------
// File   : ahb_to_apb.sv
// Owner  : Eslam Ashraf
// Brief  : Bridge from the AHB bus to the registers of the interrupt controller and the timer
// -----------------------------------------------------------------------------
// Every chip around the core needs such a bridge. This one is part of the testbench. An access
// takes one waiting cycle:
//
//   cycle     1           2            3
//   AHB       address     data, wait   data, ready
//   APB                   setup        access
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module ahb_to_apb
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // AHB slave
  input  logic [31:0] i_haddr,
  input  logic [1:0]  i_htrans,
  input  logic        i_hwrite,
  input  logic [2:0]  i_hsize,
  input  logic [31:0] i_hwdata,
  input  logic        i_hready,        // of the whole bus
  output logic        o_selected,      // this data phase belongs to the bridge
  output logic        o_hreadyout,
  output logic [31:0] o_hrdata,

  // APB master
  output logic        o_psel_clic,
  output logic        o_psel_timer,
  output logic        o_penable,
  output logic        o_pwrite,
  output logic [7:0]  o_paddr,
  output logic [3:0]  o_pstrb,
  output logic [31:0] o_pwdata,
  input  logic [31:0] i_prdata
);

import rv_rt_env_pkg::rv_rt_chip;

logic for_clic;
logic for_timer;

assign for_clic  = i_haddr inside {[rv_rt_chip::INTERRUPTS : rv_rt_chip::INTERRUPTS + 32'hFF]};
assign for_timer = i_haddr inside {[rv_rt_chip::TIMER      : rv_rt_chip::TIMER      + 32'h0F]};

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    o_psel_clic  <= 1'b0;
    o_psel_timer <= 1'b0;
    o_penable    <= 1'b0;
    o_pwrite     <= 1'b0;
    o_paddr      <= '0;
    o_pstrb      <= '0;
   end
  else if (i_hready)                   // a new address
   begin
    o_psel_clic  <= i_htrans[1] && for_clic;
    o_psel_timer <= i_htrans[1] && for_timer;
    o_penable    <= 1'b0;
    o_pwrite     <= i_hwrite;
    o_paddr      <= {i_haddr[7:2], 2'b00};

    case (i_hsize)
     3'd0    : o_pstrb <= 4'b0001 << i_haddr[1:0];
     3'd1    : o_pstrb <= 4'b0011 << i_haddr[1:0];
     default : o_pstrb <= 4'b1111;
    endcase
   end
  else
   begin
    o_penable    <= o_selected;
   end
 end

assign o_selected  = o_psel_clic || o_psel_timer;
assign o_hreadyout = o_penable;
assign o_hrdata    = i_prdata;
assign o_pwdata    = i_hwdata;

endmodule
