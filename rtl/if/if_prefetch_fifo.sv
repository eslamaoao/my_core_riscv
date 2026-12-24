// -----------------------------------------------------------------------------
// File   : if_prefetch_fifo.sv
// Owner  : Eslam Ashraf
// Brief  : Block B7: keeps up to three words until they are used
// Spec   : IF stage specification, section 11
// -----------------------------------------------------------------------------
// The aligner always sees the two oldest words. If fewer are stored, the word that
// arrives in this cycle takes the free place, so it can be used without delay.
//
//   stored words    o_first          o_second
//   0               arriving word    -
//   1               stored word 1    arriving word
//   2 or 3          stored word 1    stored word 2
// -----------------------------------------------------------------------------

module if_prefetch_fifo
  import if_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // A redirect: forget the stored words. If the target cannot be fetched, start again
  // with its fault entry.
  input  logic        i_clear,
  input  logic        i_target_fault,
  input  fetch_word_t i_target_word,

  // Without a redirect
  input  logic        i_push,
  input  fetch_word_t i_push_word,
  input  logic        i_pop,           // the oldest word is used up

  output logic [1:0]  o_count,         // stored words, 0 to 3
  output logic        o_first_valid,
  output fetch_word_t o_first,
  output logic        o_second_valid,
  output fetch_word_t o_second
);

fetch_word_t word      [0:2];          // word[0] is the oldest
fetch_word_t word_next [0:2];
logic [1:0]  count;
logic [1:0]  place;                    // where the arriving word goes
logic [1:0]  count_next;

assign o_count = count;

// -----------------------------------------------------------------------------
// What the aligner sees
// -----------------------------------------------------------------------------
// In the cycle of a redirect it still sees the old words, but it does not use them then.
// So this long path does not have to wait for the redirect.

assign o_first_valid  = (count >= 2'd1) || i_push;
assign o_first        = (count >= 2'd1) ? word[0] : i_push_word;

assign o_second_valid = (count >= 2'd2) || ((count == 2'd1) && i_push);
assign o_second       = (count >= 2'd2) ? word[1] : i_push_word;

// -----------------------------------------------------------------------------
// The next cycle: everybody moves up if the oldest word leaves
// -----------------------------------------------------------------------------

assign count_next = count + {1'b0, i_push} - {1'b0, i_pop};
assign place      = count - {1'b0, i_pop};

always_comb
 begin
  word_next[0] = i_pop ? word[1] : word[0];
  word_next[1] = i_pop ? word[2] : word[1];
  word_next[2] = word[2];

  // If the arriving word is used at once (empty FIFO), place is 3 and nothing is
  // stored.
  for (int i = 0; i < 3; i++)
   begin
    if (i_push && (place == 2'(i))) word_next[i] = i_push_word;
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    count <= 2'd0;
   end
  else if (i_clear)
   begin
    count <= {1'b0, i_target_fault};
   end
  else
   begin
    count <= count_next;
   end
 end

always_ff @(posedge i_clk)
 begin
  word <= word_next;

  if (i_clear) word[0] <= i_target_word;
 end

endmodule
