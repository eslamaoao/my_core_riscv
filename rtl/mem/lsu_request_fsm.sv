// -----------------------------------------------------------------------------
// File   : lsu_request_fsm.sv
// Owner  : Eslam Ashraf
// Brief  : Sends the one or two requests of a load, store or atomic
// Spec   : MEM stage specification, section 5.1
// -----------------------------------------------------------------------------
//   IDLE     nothing is open. The first request goes out from here, in the same
//            cycle in which the instruction reaches EX.
//   REQ1     the memory did not take the first request yet: keep asking
//   REQ2     access over two words: send the second request
//   AMO_WR   atomic operation: the old value is read, now write the new one
//
// The bus rules say that a request must stay until the memory takes it. So the
// first request only starts when nothing older can go wrong any more, and after
// that no interrupt is accepted until the FSM is back in IDLE (o_busy).
// -----------------------------------------------------------------------------

module lsu_request_fsm
(
  input  logic i_clk,
  input  logic i_rst_n,

  input  logic i_start,                // the first request may go out now
  input  logic i_two_words,            // access over two words
  input  logic i_is_amo,               // read, then write
  input  logic i_gnt,                  // the memory takes the request in this cycle
  input  logic i_first_open,           // the answer to the first request is not here yet
  input  logic i_first_error,          // it is here now, and it is an error

  output logic o_send_first,
  output logic o_send_second,          // second word, or the write of an AMO
  output logic o_first_failed,         // the instruction ends here, with an error
  output logic o_stall,                // the instruction must stay in EX
  output logic o_busy                  // in the middle of a sequence
);

typedef enum logic [1:0]
{
  IDLE,
  REQ1,
  REQ2,
  AMO_WR
} state_e;

state_e current_state;
state_e next_state;
state_e after_first;                   // where to go when the first request is taken

always_comb
 begin
  if (i_two_words)   after_first = REQ2;
  else if (i_is_amo) after_first = AMO_WR;
  else               after_first = IDLE;
 end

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
   IDLE :
    begin
     if (!i_start)     next_state = IDLE;
     else if (i_gnt)   next_state = after_first;
     else              next_state = REQ1;
    end
   REQ1 :
    begin
     if (i_gnt)        next_state = after_first;
     else              next_state = REQ1;
    end
   REQ2, AMO_WR :
    begin
     if (i_first_error)                next_state = IDLE;
     else if (o_send_second && i_gnt)  next_state = IDLE;
     else                              next_state = current_state;
    end
   default :
    begin
     next_state = IDLE;
    end
  endcase
 end

// output logic
always_comb
 begin
  o_send_first   = 1'b0;
  o_send_second  = 1'b0;
  o_first_failed = 1'b0;
  o_stall        = 1'b0;
  o_busy         = 1'b1;

  case (current_state)
   IDLE :
    begin
     o_send_first   = i_start;
     o_stall        = i_start && !(i_gnt && (after_first == IDLE));
     o_busy         = 1'b0;
    end
   REQ1 :
    begin
     o_send_first   = 1'b1;
     o_stall        = !(i_gnt && (after_first == IDLE));
    end
   REQ2, AMO_WR :
    begin
     o_send_second  = !i_first_open && !i_first_error;
     o_first_failed = i_first_error;
     o_stall        = !(i_first_error || (o_send_second && i_gnt));
    end
   default :
    begin
     o_busy         = 1'b0;
    end
  endcase
 end

endmodule
