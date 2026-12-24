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
//
// Everything is worked out for two cases, NEXT and TARGET, see if_pkg.sv.
// -----------------------------------------------------------------------------

module if_request_ctrl
  import if_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // Pipeline controller
  input  logic        i_fetch_enable,       // 0 = the core sleeps
  input  logic        i_redirect_valid,
  input  logic        i_redirect_vec,       // the target is an entry of the handler table
  output logic        o_idle,               // nothing is on its way

  // Next-address logic (B1)
  input  logic        i_waits_for_table,    // the next word is an entry of the handler table
  input  logic        i_handler_ready,      // the next word is the handler of an interrupt
  output logic        o_accepted,
  output logic        o_new_fault,          // the word cannot be fetched
  output logic        o_table_word_valid,

  // Address decoder (B2) and memory protection (B3), for both cases
  input  logic [1:0]  i_in_rom,
  input  logic [1:0]  i_in_itcm,
  input  logic [1:0]  i_in_flash,
  input  logic [1:0]  i_allowed,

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

  output logic        o_kill,               // both memories: drop the open answers

  // Prefetch FIFO (B7)
  input  logic [1:0]  i_fifo_count,
  output logic        o_push,               // only counts without a redirect
  output fetch_word_t o_push_word,
  output logic        o_target_fault,       // only counts with a redirect: its target
  output fetch_word_t o_target_word         // cannot be fetched, and this is the fault entry
);

localparam int unsigned FIFO_WORDS = 3;

logic [1:0]  open;                     // requests whose answer is not here yet
logic        open_in_flash;            // they went to the flash, not to ITCM or ROM
logic        stopped;                  // a fault was found: wait for the next redirect
logic        table_asked;              // the table entry is already requested

logic [1:0]  open_now;                 // the same, after a jump to a handler
logic        stopped_now;
logic        room;
logic        same_memory;

// For both cases
logic [1:0]  known;                    // there is a memory at the address
logic [1:0]  legal;                    // and the program may run code from it
logic [1:0]  want;
logic [1:0]  send;
logic [1:0]  fault;
logic [1:0]  itcm_req;
logic [1:0]  cache_req;

logic        answer;
logic        answer_err;
logic [31:0] answer_data;

// -----------------------------------------------------------------------------
// 1. Send a request?
// -----------------------------------------------------------------------------

assign known         = i_in_rom | i_in_itcm | i_in_flash;
assign legal         = known & i_allowed;

// No redirect. After a jump to a handler, the older requests do not count any more.
assign open_now      = i_handler_ready ? 2'd0 : open;
assign stopped_now   = i_handler_ready ? 1'b0 : stopped;
assign room          = ({1'b0, i_fifo_count} + {1'b0, open_now}) < 3'(FIFO_WORDS);
assign same_memory   = (open_now == 2'd0) || (open_in_flash == i_in_flash[NEXT]);

assign want [NEXT]   = i_fetch_enable && !stopped_now && room &&
                       !(i_waits_for_table && table_asked);
assign send [NEXT]   = want[NEXT] &&  legal[NEXT] && same_memory;
assign fault[NEXT]   = want[NEXT] && !legal[NEXT] && (open_now == 2'd0);  // after all answers

// A redirect. Now the FIFO is empty, and nothing that is on its way counts any more.
assign want [TARGET] = i_fetch_enable;
assign send [TARGET] = want[TARGET] &&  legal[TARGET];
assign fault[TARGET] = want[TARGET] && !legal[TARGET];

// The redirect chooses.
assign itcm_req      = send & (i_in_rom | i_in_itcm);
assign cache_req     = send & i_in_flash;

assign o_itcm_req    = itcm_req [i_redirect_valid];
assign o_cache_req   = cache_req[i_redirect_valid];
assign o_new_fault   = fault    [i_redirect_valid];
assign o_accepted    = (o_itcm_req && i_itcm_gnt) || (o_cache_req && i_cache_gnt);
assign o_kill        = i_redirect_valid || i_handler_ready;

// -----------------------------------------------------------------------------
// 2. An answer arrives, or the next word cannot be fetched
// -----------------------------------------------------------------------------

// All open requests went to the same memory (rule 2), so it is known who answers.
assign answer      = (i_itcm_rvalid || i_cache_rvalid) && !i_handler_ready;
assign answer_data = open_in_flash ? i_cache_rdata : i_itcm_rdata;
assign answer_err  = open_in_flash ? i_cache_err   : i_itcm_err;

always_comb
 begin
  o_push            = 1'b0;
  o_push_word.data  = answer_data;
  o_push_word.fault = 1'b0;
  o_push_word.cause = FLT_PMP;
  o_push_word.vec   = i_waits_for_table;

  if (fault[NEXT])
   begin
    o_push            = 1'b1;
    o_push_word.fault = 1'b1;
    o_push_word.cause = known[NEXT] ? FLT_PMP : FLT_NO_MEMORY;
   end
  else if (answer && answer_err)
   begin
    o_push            = 1'b1;
    o_push_word.fault = 1'b1;
    o_push_word.cause = open_in_flash ? FLT_FLASH : FLT_ITCM;
   end
  else if (answer && !i_waits_for_table)
   begin
    o_push            = 1'b1;
   end
 end

// A word of the handler table goes to B1, not into the FIFO.
assign o_table_word_valid = answer && !answer_err && i_waits_for_table;

// -----------------------------------------------------------------------------
// 3. The target of a redirect cannot be fetched
// -----------------------------------------------------------------------------

assign o_target_fault = fault[TARGET];

always_comb
 begin
  o_target_word.data  = 32'd0;
  o_target_word.fault = 1'b1;
  o_target_word.cause = known[TARGET] ? FLT_PMP : FLT_NO_MEMORY;
  o_target_word.vec   = i_redirect_vec;
 end

// -----------------------------------------------------------------------------
// 4. Registers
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
    if (o_accepted) open_in_flash <= i_in_flash[i_redirect_valid];

    if (i_redirect_valid)
     begin
      open        <= {1'b0, o_accepted};
      stopped     <= fault[TARGET];
      table_asked <= i_redirect_vec && o_accepted;
     end
    else
     begin
      open        <= open_now + {1'b0, o_accepted} - {1'b0, answer};
      stopped     <= stopped_now || fault[NEXT] || (answer && answer_err);
      table_asked <= table_asked || (i_waits_for_table && o_accepted);
     end
   end
 end

assign o_idle = (open == 2'd0) && !i_cache_busy;

endmodule
