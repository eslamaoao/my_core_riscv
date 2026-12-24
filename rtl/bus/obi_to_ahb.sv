// -----------------------------------------------------------------------------
// File   : obi_to_ahb.sv
// Owner  : Eslam Ashraf
// Brief  : Bridge from the data port of the core to the AHB-Lite bus
// Spec   : MEM stage specification, sections 2.4, 3.10 and 4.3
// -----------------------------------------------------------------------------
// AHB sends the address in one cycle and the data in the next ones:
//
//   cycle        1         2         3         4
//   address      A         B ...
//   HREADY       1         0         0         1        the device needs 2 cycles more
//   data                   - - - - - - - - -   of A
//
// Three things are special:
//
//   - AHB has no byte enables. A write of bytes that are not a normal size, for
//     example the 3 bytes 1110, is sent as two transfers.
//   - A device that never answers would stop the core for ever. After TIMEOUT waiting
//     cycles the bridge gives up and reports an error.
//   - The bus is then still blocked. The bridge takes the next request when the bus
//     itself has ended the old one (HREADY = 1).
// -----------------------------------------------------------------------------

module obi_to_ahb
  import core_pkg::*;
#(
  parameter int unsigned TIMEOUT = 16
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // Data port of the core
  input  data_req_t   i_req,
  output data_rsp_t   o_rsp,

  // AHB-Lite master
  output logic [31:0] o_haddr,
  output logic [1:0]  o_htrans,        // 10 = transfer, 00 = idle
  output logic        o_hwrite,
  output logic [2:0]  o_hsize,         // 000 byte, 001 half-word, 010 word
  output logic [2:0]  o_hburst,
  output logic [3:0]  o_hprot,
  output logic        o_hmastlock,
  output logic [31:0] o_hwdata,
  input  logic [31:0] i_hrdata,
  input  logic        i_hready,
  input  logic        i_hresp          // 1 = error
);

localparam int unsigned COUNT_BITS   = $clog2(TIMEOUT + 1);

localparam logic [1:0] HTRANS_IDLE   = 2'b00;
localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
localparam logic [2:0] SIZE_BYTE     = 3'b000;
localparam logic [2:0] SIZE_HALF     = 3'b001;
localparam logic [2:0] SIZE_WORD     = 3'b010;

typedef enum logic [1:0]
{
  IDLE,                                // nothing is open
  FIRST_HALF,                          // data of the first of two transfers
  LAST,                                // data of the last or only transfer
  HUNG                                 // given up: wait until the bus is free
} state_e;

state_e      current_state;
state_e      next_state;

// Address part of a transfer
typedef struct packed
{
  logic [31:0] addr;
  logic [2:0]  size;
  logic        write;
  logic        lock;
  logic        machine;
} transfer_t;

transfer_t   first;                    // from the request in this cycle
transfer_t   second;
transfer_t   second_saved;
logic        two_transfers;

logic [COUNT_BITS-1:0] waited;         // cycles since the request was taken
logic        last_cycle;               // of the time that a device gets
logic        timeout;
logic        first_error;
logic        taken;

// -----------------------------------------------------------------------------
// 1. Byte enables to size and address
// -----------------------------------------------------------------------------

logic [1:0]  offset_1;
logic [1:0]  offset_2;
logic [2:0]  size_1;
logic [2:0]  size_2;

always_comb
 begin
  offset_1      = 2'd0;
  size_1        = SIZE_WORD;
  offset_2      = 2'd2;
  size_2        = SIZE_BYTE;
  two_transfers = 1'b0;

  unique case (i_req.be)
   4'b0001 : {offset_1, size_1} = {2'd0, SIZE_BYTE};
   4'b0010 : {offset_1, size_1} = {2'd1, SIZE_BYTE};
   4'b0100 : {offset_1, size_1} = {2'd2, SIZE_BYTE};
   4'b1000 : {offset_1, size_1} = {2'd3, SIZE_BYTE};
   4'b0011 : {offset_1, size_1} = {2'd0, SIZE_HALF};
   4'b1100 : {offset_1, size_1} = {2'd2, SIZE_HALF};
   4'b1111 : {offset_1, size_1} = {2'd0, SIZE_WORD};

   // Not a normal size. A read takes the whole word, a write needs two transfers.
   default :
    begin
     if (i_req.we)
      begin
       two_transfers = 1'b1;
       offset_1      = i_req.be[0] ? 2'd0      : 2'd1;     // 0111      : 0110, 1110
       size_1        = i_req.be[0] ? SIZE_HALF : SIZE_BYTE;
       size_2        = i_req.be[3] ? SIZE_HALF : SIZE_BYTE;// 1110      : 0110, 0111
      end
    end
  endcase
 end

always_comb
 begin
  first.addr    = {i_req.addr[31:2], offset_1};
  first.size    = size_1;
  first.write   = i_req.we;
  first.lock    = i_req.lock;
  first.machine = i_req.machine;

  second        = first;
  second.addr   = {i_req.addr[31:2], offset_2};
  second.size   = size_2;
 end

// -----------------------------------------------------------------------------
// 2. State machine
// -----------------------------------------------------------------------------

// The next address can go out while the data of the last transfer arrives.
assign o_rsp.gnt  = i_hready && (current_state != FIRST_HALF);
assign taken      = i_req.req && o_rsp.gnt;
assign last_cycle = (waited == TIMEOUT);
assign timeout    = last_cycle && !i_hready;

// state transition
always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    current_state <= IDLE;
   end
  else
   begin
    current_state <= next_state;
   end
 end

// next state logic
always_comb
 begin
  case (current_state)
   FIRST_HALF :
    begin
     if (timeout)       next_state = HUNG;
     else if (i_hready) next_state = LAST;
     else               next_state = FIRST_HALF;
    end
   default :                                               // IDLE, LAST and HUNG
    begin
     if (taken)         next_state = two_transfers ? FIRST_HALF : LAST;
     else if (i_hready) next_state = IDLE;
     else if (timeout)  next_state = HUNG;
     else               next_state = current_state;
    end
  endcase
 end

// output logic
always_comb
 begin
  o_htrans     = taken ? HTRANS_NONSEQ : HTRANS_IDLE;
  o_haddr      = first.addr;
  o_hsize      = first.size;
  o_hwrite     = first.write;
  o_hmastlock  = first.lock;
  o_hprot      = {2'b00, first.machine, 1'b1};
  o_rsp.rvalid = 1'b0;
  o_rsp.err    = 1'b0;

  case (current_state)
   FIRST_HALF :
    begin
     o_htrans     = HTRANS_NONSEQ;
     o_haddr      = second_saved.addr;
     o_hsize      = second_saved.size;
     o_hwrite     = second_saved.write;
     o_hmastlock  = second_saved.lock;
     o_hprot      = {2'b00, second_saved.machine, 1'b1};
     o_rsp.rvalid = timeout;
     o_rsp.err    = timeout;
    end
   LAST :
    begin
     o_rsp.rvalid = i_hready || timeout;
     o_rsp.err    = i_hresp || first_error || timeout;
    end
   default : ;
  endcase
 end

assign o_rsp.rdata = i_hrdata;
assign o_hburst    = 3'b000;                               // single transfers only

// -----------------------------------------------------------------------------
// 3. What the data phase needs
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    waited       <= '0;
    first_error  <= 1'b0;
    second_saved <= '0;
    o_hwdata     <= '0;
   end
  else if (taken)
   begin
    waited       <= '0;
    first_error  <= 1'b0;
    second_saved <= second;
    o_hwdata     <= i_req.wdata;
   end
  else
   begin
    if (!last_cycle)                               waited      <= waited + 1'b1;
    if ((current_state == FIRST_HALF) && i_hready) first_error <= i_hresp;
   end
 end

endmodule
