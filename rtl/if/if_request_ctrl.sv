// -----------------------------------------------------------------------------
// File   : if_request_ctrl.sv
// Owner  : Eslam Ashraf
// Brief  : Block B4: sends the fetch requests and sorts the answers
// Spec   : IF stage specification, section 8
// -----------------------------------------------------------------------------
// A new request can go out before the last answer is back. Three rules keep that
// safe:
//
//   1. Only ask if the FIFO will have room for the answer. Memory cannot be
//      stopped once it has started.
//   2. Stay with one memory until all its answers are here. The ITCM needs 1 cycle
//      and the flash up to 160, so their answers could overtake each other.
//   3. After a redirect, forget everything that is on its way.
//
// An address that is not allowed is never sent. It makes a fault entry instead,
// which moves through the FIFO like a word and traps when it reaches WB.
// -----------------------------------------------------------------------------

module if_request_ctrl
  import if_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // Pipeline controller
  input  logic        i_fetch_enable,  // 0 = the core sleeps
  input  logic        i_redirect_valid,
  output logic        o_idle,          // nothing is on its way

  // Next-address logic (B1)
  input  logic        i_reads_table,   // the word is an entry of the handler table
  input  logic        i_handler_valid, // jump to the handler that was read from it
  output logic        o_accepted,
  output logic        o_table_word_valid,
  output logic        o_table_fault,

  // Address decoder (B2) and memory protection (B3)
  input  logic        i_in_rom,
  input  logic        i_in_itcm,
  input  logic        i_in_flash,
  input  logic        i_allowed,

  // ITCM and boot ROM (B5)
  output logic        o_itcm_req,
  input  logic        i_itcm_gnt,
  input  logic        i_itcm_rvalid,
  input  logic [31:0] i_itcm_rdata,
  input  logic        i_itcm_err,

  // Instruction cache (B6)
  output logic        o_cache_req,
  input  logic        i_cache_gnt,
  input  logic        i_cache_rvalid,
  input  logic [31:0] i_cache_rdata,
  input  logic        i_cache_err,
  input  logic        i_cache_busy,

  output logic        o_kill,          // both memories: drop the open answers

  // Prefetch FIFO (B7)
  input  logic [1:0]  i_fifo_count,
  output logic        o_push,
  output fetch_word_t o_push_word
);

localparam int unsigned FIFO_WORDS = 3;

logic [1:0]  open;                     // requests whose answer is not here yet
logic        open_in_flash;            // they went to the flash, not to ITCM or ROM
logic        stopped;                  // a fault was found: wait for the next redirect
logic        table_asked;              // the table entry is already requested

logic        jump;
logic [1:0]  open_now;                 // the same, after a redirect in this cycle
logic [1:0]  count_now;
logic        stopped_now;
logic        table_asked_now;

logic        room;
logic        want;
logic        legal;
logic        same_memory;
logic        send;
logic        new_fault;
logic        answer;
logic        answer_err;
logic [31:0] answer_data;

// -----------------------------------------------------------------------------
// 1. A redirect counts at once
// -----------------------------------------------------------------------------

assign jump            = i_redirect_valid || i_handler_valid;
assign o_kill          = jump;

assign open_now        = jump             ? 2'd0 : open;
assign count_now       = i_redirect_valid ? 2'd0 : i_fifo_count;
assign stopped_now     = jump             ? 1'b0 : stopped;
assign table_asked_now = i_redirect_valid ? 1'b0 : table_asked;

// -----------------------------------------------------------------------------
// 2. Send a request?
// -----------------------------------------------------------------------------

assign room        = ({1'b0, count_now} + {1'b0, open_now}) < 3'(FIFO_WORDS);
assign want        = i_fetch_enable && !stopped_now && room &&
                     !(i_reads_table && table_asked_now);
assign legal       = (i_in_rom || i_in_itcm || i_in_flash) && i_allowed;
assign same_memory = (open_now == 2'd0) || (open_in_flash == i_in_flash);
assign send        = want && legal && same_memory;

assign o_itcm_req  = send && (i_in_rom || i_in_itcm);
assign o_cache_req = send && i_in_flash;
assign o_accepted  = (o_itcm_req && i_itcm_gnt) || (o_cache_req && i_cache_gnt);

// -----------------------------------------------------------------------------
// 3. Fault entry for an illegal address, after all older answers are in
// -----------------------------------------------------------------------------

assign new_fault   = want && !legal && (open_now == 2'd0);

// -----------------------------------------------------------------------------
// 4. An answer arrives
// -----------------------------------------------------------------------------

// All open requests went to the same memory (rule 2), so it is known who answers.
assign answer      = (i_itcm_rvalid || i_cache_rvalid) && !jump;
assign answer_data = open_in_flash ? i_cache_rdata : i_itcm_rdata;
assign answer_err  = open_in_flash ? i_cache_err   : i_itcm_err;

always_comb
 begin
  o_push            = 1'b0;
  o_push_word.data  = answer_data;
  o_push_word.fault = 1'b0;
  o_push_word.cause = FLT_PMP;
  o_push_word.vec   = 1'b0;

  if (new_fault)
   begin
    o_push            = 1'b1;
    o_push_word.fault = 1'b1;
    o_push_word.cause = (i_in_rom || i_in_itcm || i_in_flash) ? FLT_PMP : FLT_NO_MEMORY;
    o_push_word.vec   = i_reads_table;
   end
  else if (answer && answer_err)
   begin
    o_push            = 1'b1;
    o_push_word.fault = 1'b1;
    o_push_word.cause = open_in_flash ? FLT_FLASH : FLT_ITCM;
    o_push_word.vec   = i_reads_table;
   end
  else if (answer && !i_reads_table)
   begin
    o_push            = 1'b1;
   end
 end

// A word of the handler table goes to B1, not into the FIFO.
assign o_table_word_valid = answer && !answer_err && i_reads_table;
assign o_table_fault      = new_fault && i_reads_table;

// -----------------------------------------------------------------------------
// 5. Registers
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    open          <= 2'd0;
    open_in_flash <= 1'b0;
    stopped       <= 1'b0;
    table_asked   <= 1'b0;
   end
  else
   begin
    open          <= open_now + {1'b0, o_accepted} - {1'b0, answer};
    stopped       <= stopped_now || new_fault || (answer && answer_err);
    table_asked   <= (table_asked_now || (i_reads_table && o_accepted)) && !i_handler_valid;

    if (o_accepted) open_in_flash <= i_in_flash;
   end
 end

assign o_idle = (open == 2'd0) && !i_cache_busy;

endmodule
