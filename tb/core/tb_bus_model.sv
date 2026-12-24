// -----------------------------------------------------------------------------
// File   : tb_bus_model.sv
// Owner  : Eslam Ashraf
// Brief  : Everything outside the core: SRAM, flash, devices. For simulation only.
// -----------------------------------------------------------------------------
// It behaves like the world outside in the core explorer:
//
//   0x3000_0000   SRAM, 2 waiting cycles
//   0x4000_0000   UART: a write prints a character
//   0x4000_0010   LEDs
//   0x4000_0014   switches
//   0x4000_0E00   a device that never answers
//   0x4000_0F00   a device that always answers with an error
//   0x4000_2000   timer registers       (inside rv_rt_top, over APB)
//   0x4000_8000   interrupt registers   (inside rv_rt_top, over APB)
//   0x6000_0000   flash: data over the bus, code lines over the refill port
//
// The number of waiting cycles can be changed while the simulation runs.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_bus_model
  import memory_map_pkg::*;
#(
  parameter int BUS_TIMEOUT = 16
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // AHB-Lite slave
  input  logic [31:0] i_haddr,
  input  logic [1:0]  i_htrans,
  input  logic        i_hwrite,
  input  logic [2:0]  i_hsize,
  input  logic [31:0] i_hwdata,
  output logic [31:0] o_hrdata,
  output logic        o_hready,
  output logic        o_hresp,

  // APB master, for the registers of the interrupt controller and the timer
  output logic        o_psel_clic,
  output logic        o_psel_timer,
  output logic        o_penable,
  output logic        o_pwrite,
  output logic [7:0]  o_paddr,
  output logic [3:0]  o_pstrb,
  output logic [31:0] o_pwdata,
  input  logic [31:0] i_prdata,

  // Flash lines for the instruction cache
  input  logic        i_refill_req,
  input  logic [31:0] i_refill_addr,
  output logic        o_refill_gnt,
  output logic        o_refill_rvalid,
  output logic [31:0] o_refill_rdata
);

localparam logic [31:0] UART   = PERIPH_BASE + 32'h0000;
localparam logic [31:0] LED    = PERIPH_BASE + 32'h0010;
localparam logic [31:0] SWITCH = PERIPH_BASE + 32'h0014;
localparam logic [31:0] DEAD   = PERIPH_BASE + 32'h0E00;
localparam logic [31:0] BROKEN = PERIPH_BASE + 32'h0F00;

// Waiting cycles, set by the testbench
int          sram_wait   = 2;
int          periph_wait = 2;
int          flash_wait  = 12;         // one word over the bus
int          flash_word  = 20;         // each word of a line for the cache

logic [31:0] mem [int unsigned];       // SRAM, flash, and the rest of the devices
logic [7:0]  led;
logic [31:0] switches = 32'd0;
string       uart_text = "";

function automatic logic [31:0] read_word (input logic [31:0] addr);
 read_word = mem.exists(addr) ? mem[addr] : 32'd0;
endfunction

// -----------------------------------------------------------------------------
// AHB: remember the address, wait, then give or take the data
// -----------------------------------------------------------------------------

logic        busy;                     // a transfer is in its data phase
logic [31:0] addr;                     // byte address
logic [31:0] word;                     // word address
logic [2:0]  size;
logic        write;
int          left;                     // waiting cycles that are left
logic        error;
logic        given_up;                 // the bridge does not wait any more: do nothing
logic        is_clic;
logic        is_timer;
logic [3:0]  strobe;

assign word     = {addr[31:2], 2'b00};
assign is_clic  = busy && (word >= PERIPH_BASE + 32'h8000) && (word < PERIPH_BASE + 32'h8100);
assign is_timer = busy && (word >= PERIPH_BASE + 32'h2000) && (word < PERIPH_BASE + 32'h2010);

always_comb
 begin
  case (size)
   3'b000  : strobe = 4'b0001 << addr[1:0];
   3'b001  : strobe = 4'b0011 << addr[1:0];
   default : strobe = 4'b1111;
  endcase
 end

assign o_hready = !busy || (left == 0);
assign o_hresp  = busy && error && (left <= 1);           // an error takes two cycles

always_comb
 begin
  o_hrdata = 32'hDEAD_BEEF;                                // nobody may use this value

  if (busy && (left == 0) && !write && !error)
   begin
    if (is_clic || is_timer)  o_hrdata = i_prdata;
    else if (word == LED)     o_hrdata = {24'd0, led};
    else if (word == SWITCH)  o_hrdata = switches;
    else                      o_hrdata = read_word(word);
   end
 end

function automatic int waits_for (input logic [31:0] a);
 case (region_of(a))
  REGION_SRAM  : waits_for = sram_wait;
  REGION_FLASH : waits_for = flash_wait;
  default      : waits_for = periph_wait;
 endcase

 if ({a[31:2], 2'b00} == BROKEN) waits_for = 1;

 // The bus itself ends a transfer that nobody answers, one cycle after the bridge has
 // given up.
 if (({a[31:2], 2'b00} == DEAD) || (waits_for > BUS_TIMEOUT)) waits_for = BUS_TIMEOUT + 1;
endfunction

always @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    busy  <= 1'b0;
    left  <= 0;
    error <= 1'b0;
    led   <= 8'd0;
   end
  else
   begin
    // End of a data phase: take the data
    if (busy && (left == 0) && write && !error && !given_up && !is_clic && !is_timer)
     begin
      logic [31:0] value;

      value = read_word(word);
      for (int i = 0; i < 4; i++) if (strobe[i]) value[8*i +: 8] = i_hwdata[8*i +: 8];

      if (word == UART)     uart_text = {uart_text, string'(i_hwdata[7:0])};
      else if (word == LED) led <= i_hwdata[7:0];
      else                  mem[word] = value;
     end

    // Next address phase
    if (o_hready)
     begin
      busy <= i_htrans[1];

      if (i_htrans[1])
       begin
        addr     <= i_haddr;
        size     <= i_hsize;
        write    <= i_hwrite;
        left     <= waits_for(i_haddr);
        given_up <= (waits_for(i_haddr) > BUS_TIMEOUT);
        error    <= ({i_haddr[31:2], 2'b00} == BROKEN);
       end
     end
    else
     begin
      left <= left - 1;
     end
   end
 end

// -----------------------------------------------------------------------------
// AHB to APB: setup in the last waiting cycle, access in the cycle after it
// -----------------------------------------------------------------------------

assign o_psel_clic  = is_clic  && (left <= 1);
assign o_psel_timer = is_timer && (left <= 1);
assign o_penable    = (left == 0);
assign o_pwrite     = write;
assign o_paddr      = {addr[7:2], 2'b00};
assign o_pstrb      = strobe;
assign o_pwdata     = i_hwdata;

// -----------------------------------------------------------------------------
// Lines for the instruction cache: 8 words, one every flash_word cycles
// -----------------------------------------------------------------------------

logic        sending;
logic [31:0] line;
int          sent;
int          timer;

assign o_refill_gnt    = i_refill_req && !sending;
assign o_refill_rvalid = sending && (timer == 1);
assign o_refill_rdata  = o_refill_rvalid ? read_word(line + 32'(4*sent)) : 32'hDEAD_BEEF;

always @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    sending <= 1'b0;
   end
  else if (o_refill_gnt)
   begin
    sending <= 1'b1;
    line    <= i_refill_addr;
    sent    <= 0;
    timer   <= flash_word;
   end
  else if (sending)
   begin
    timer <= timer - 1;

    if (timer == 1)
     begin
      timer <= flash_word;
      sent  <= sent + 1;
      if (sent == 7) sending <= 1'b0;
     end
   end
 end

endmodule
