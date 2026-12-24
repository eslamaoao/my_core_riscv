// -----------------------------------------------------------------------------
// File   : tb_obi_to_ahb.sv
// Owner  : Eslam Ashraf
// Brief  : Bridge to the bus, with random waits, errors and devices that hang
// Spec   : MEM stage specification, sections 2.4, 4.3 and 9.1
// -----------------------------------------------------------------------------
// The test sends random reads and writes with all legal byte enables. The bus model
// follows the AHB-Lite rules and checks that the bridge does too.
//
//   - every request gets exactly one answer
//   - every byte arrives at the right place, also when a write needs two transfers
//   - an error on the bus gives an error in the answer
//   - a device that hangs gives an error after exactly 16 waiting cycles, and the next
//     request works again
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_obi_to_ahb;

import core_pkg::*;

logic        clk   = 1'b0;
logic        rst_n = 1'b0;
data_req_t   req   = '0;
data_rsp_t   rsp;
logic [31:0] haddr;
logic [1:0]  htrans;
logic        hwrite;
logic [2:0]  hsize;
logic [2:0]  hburst;
logic [3:0]  hprot;
logic        hmastlock;
logic [31:0] hwdata;
logic [31:0] hrdata;
logic        hready;
logic        hresp;

always #5 clk = !clk;

obi_to_ahb dut
(
  .i_clk       (clk),
  .i_rst_n     (rst_n),
  .i_req       (req),
  .o_rsp       (rsp),
  .o_haddr     (haddr),
  .o_htrans    (htrans),
  .o_hwrite    (hwrite),
  .o_hsize     (hsize),
  .o_hburst    (hburst),
  .o_hprot     (hprot),
  .o_hmastlock (hmastlock),
  .o_hwdata    (hwdata),
  .i_hrdata    (hrdata),
  .i_hready    (hready),
  .i_hresp     (hresp)
);

int errors = 0;

task automatic check (input logic ok, input string what);
 if (ok !== 1'b1)
  begin
   errors++;
   if (errors <= 20) $display("ERROR  %s, at %0t", what, $time);
  end
endtask

// -----------------------------------------------------------------------------
// The bus: one device with 64 bytes
// -----------------------------------------------------------------------------

logic [7:0]  mem  [0:63];
logic        busy = 1'b0;
logic [31:0] a;
logic [2:0]  s;
logic        w;
int          left = 0;
logic        bad  = 1'b0;              // answers with an error
logic        hang = 1'b0;              // does not answer in time
logic        seen_bad;                 // since the request started
logic        seen_hang;
int          transfers = 0;

assign hready = !busy || (left == 0);
assign hresp  = busy && bad && (left <= 1);

always_comb
 begin
  hrdata = 32'hxxxx_xxxx;
  if (busy && (left == 0) && !w && !bad)
   begin
    for (int i = 0; i < (1 << s); i++) hrdata[8*(a[1:0]+i) +: 8] = mem[a[5:0]+i];
   end
 end

always @(posedge clk)
 begin
  if (busy && (left == 0) && w && !bad && !hang)
   begin
    for (int i = 0; i < (1 << s); i++) mem[a[5:0]+i] = hwdata[8*(a[1:0]+i) +: 8];
   end

  if (hready)
   begin
    busy <= htrans[1];
    if (htrans[1])
     begin
      check((haddr % (1 << hsize)) == 0, "a transfer starts at a multiple of its size");
      check((hsize <= 3'b010) && (hburst == 3'b000) && hprot[0], "size, burst and protection");
      check({hwrite, hmastlock, hprot[1]} == {req.we, req.lock, req.machine}, "direction, lock and mode");
      a    <= haddr;
      s    <= hsize;
      w    <= hwrite;
      bad  <= 1'b0;
      hang <= 1'b0;
      left <= $urandom_range(3);
      transfers++;

      case ($urandom_range(19))
       0 :
        begin
         bad      <= 1'b1;
         left     <= $urandom_range(3, 1);
         seen_bad  = 1'b1;
        end
       1 :
        begin
         hang     <= 1'b1;
         left     <= $urandom_range(40, 17);
         seen_hang = 1'b1;
        end
       default : ;
      endcase
     end
   end
  else
   begin
    left <= left - 1;
   end
 end

// While a transfer waits, the address part of the next one must not change. Only when
// the bridge has given up it may be taken back.
logic [40:0] address_part;
logic [40:0] last_address_part;
logic [31:0] last_hwdata;
logic        last_waits = 1'b0;

assign address_part = {htrans, haddr, hwrite, hsize, hprot[1], hmastlock, 1'b0};

always @(posedge clk)
 begin
  if (last_waits && busy && !hang) check(address_part == last_address_part, "address stays while the bus waits");
  if (busy && (left > 0) && w)          check(hwdata == last_hwdata || !last_waits, "write data stays");
  last_waits        <= busy && !hready && htrans[1];
  last_address_part <= address_part;
  last_hwdata       <= hwdata;
 end

// -----------------------------------------------------------------------------
// The core
// -----------------------------------------------------------------------------

initial
 begin
  logic [7:0] want [0:63];
  logic [7:0] known;
  int         waited;
  static int         tests    = 0;
  static int         failures = 0;            // requests that ended with an error
  int         last_transfers;

  for (int i = 0; i < 64; i++)
   begin
    mem[i]  = $urandom;
    want[i] = mem[i];
   end
  repeat (2) @(posedge clk);
  #1 rst_n = 1'b1;

  for (int n = 0; n < 30000; n++)
   begin
    // A new request, often directly behind the last answer
    if ($urandom_range(2) == 0) repeat ($urandom_range(3)) @(posedge clk);
    #1;
    req.req     = 1'b1;
    req.addr    = 4 * $urandom_range(15);
    req.we      = $urandom_range(1);
    req.wdata   = $urandom;
    req.lock    = $urandom_range(1);
    req.machine = $urandom_range(1);
    case ($urandom_range(9))
     0       : req.be = 4'b0001;
     1       : req.be = 4'b0010;
     2       : req.be = 4'b0100;
     3       : req.be = 4'b1000;
     4       : req.be = 4'b0011;
     5       : req.be = 4'b1100;
     6       : req.be = 4'b0110;
     7       : req.be = 4'b1110;
     8       : req.be = 4'b0111;
     default : req.be = 4'b1111;
    endcase
    #1;
    while (!rsp.gnt)
     begin
      @(posedge clk);
      #2;
     end
    seen_bad       = 1'b0;
    seen_hang      = 1'b0;
    last_transfers = transfers;
    @(posedge clk);
    #1 req.req = 1'b0;
    #1;

    // The answer
    waited = 0;
    while (!rsp.rvalid)
     begin
      @(posedge clk);
      #2;
      waited++;
      if (waited > 60) $fatal(1, "tb_obi_to_ahb: no answer");
     end
    tests++;

    check(rsp.err == (seen_bad || seen_hang), "error in the answer");
    if (seen_hang && !seen_bad) check(waited == 16, "give up after 16 waiting cycles");
    if (rsp.err) failures++;

    if (!rsp.err)
     begin
      if (req.we && (req.be inside {4'b0110, 4'b1110, 4'b0111})) check(transfers == last_transfers + 2, "two transfers");
      else                                                       check(transfers == last_transfers + 1, "one transfer");
     end

    for (int i = 0; i < 4; i++)
     begin
      if (req.be[i])
       begin
        if (req.we)            want[req.addr[5:0]+i] = rsp.err ? 8'hxx : req.wdata[8*i +: 8];
        else if (!rsp.err)     check(rsp.rdata[8*i +: 8] === mem[req.addr[5:0]+i], "read data");
       end
     end
   end

  // Every byte that was written without an error must be there
  repeat (60) @(posedge clk);
  for (int i = 0; i < 64; i++)
   begin
    known = want[i];
    if (known !== 8'hxx) check(mem[i] == known, $sformatf("byte %0d", i));
   end

  $display("tb_obi_to_ahb: %0d requests, %0d transfers, %0d ended with an error", tests, transfers, failures);
  $display("tb_obi_to_ahb: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
