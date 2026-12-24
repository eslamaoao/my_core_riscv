// -----------------------------------------------------------------------------
// File   : if_next_addr.sv
// Owner  : Eslam Ashraf
// Brief  : Block B1: which word does IF fetch in this cycle?
// Spec   : IF stage specification, section 5
// -----------------------------------------------------------------------------
//   1. a redirect        the target, in the same cycle in which it comes
//   2. a handler address that was read from the handler table
//   3. otherwise         the next word in the row
//
// Vectored interrupt: the redirect does not point at code but at an entry of the
// handler table. IF reads that word, and jumps to the address in it.
// -----------------------------------------------------------------------------

module if_next_addr
(
  input  logic        i_clk,
  input  logic        i_rst_n,
  input  logic [31:0] i_boot_addr,

  // From the pipeline controller
  input  logic        i_redirect_valid,
  input  logic [31:0] i_redirect_pc,
  input  logic        i_redirect_vec,       // the target is a table entry

  // From the request controller (B4)
  input  logic        i_accepted,           // the request for this word was taken
  input  logic        i_table_word_valid,   // the table entry is here
  input  logic [31:0] i_table_word,
  input  logic        i_table_fault,        // the table entry cannot be read

  output logic [31:0] o_fetch_addr,         // the word to fetch now
  output logic [31:0] o_next_addr,          // the same, if there were no redirect
  output logic        o_reads_table,        // it is an entry of the handler table
  output logic        o_handler_valid,      // jump to the interrupt handler now
  output logic [31:0] o_handler_pc
);

logic [31:2] next_word;                // next word, if nothing special happens
logic        waits_for_table;
logic        handler_ready;
logic [31:1] handler;

// -----------------------------------------------------------------------------
// The address of this cycle
// -----------------------------------------------------------------------------

assign o_next_addr     = {handler_ready    ? handler[31:2]       : next_word,         2'b00};
assign o_fetch_addr    = {i_redirect_valid ? i_redirect_pc[31:2] : o_next_addr[31:2], 2'b00};

assign o_reads_table   = i_redirect_valid ? i_redirect_vec : waits_for_table;
assign o_handler_valid = handler_ready && !i_redirect_valid;
assign o_handler_pc    = {handler, 1'b0};

// -----------------------------------------------------------------------------
// The address of the next cycle
// -----------------------------------------------------------------------------
// If the memory did not take the request, ask for the same word again. All possible
// addresses are calculated first: the redirect and i_accepted come late, and only choose.
//
// The boot address comes from outside, so it is not a constant. It is loaded with the
// clock while the reset is active. An asynchronous load would need latches.

logic [31:2] after_redirect;
logic [31:2] after_next;

assign after_redirect = i_redirect_pc[31:2] + 30'd1;
assign after_next     = o_next_addr[31:2]   + 30'd1;

always_ff @(posedge i_clk)
 begin
  if (!i_rst_n)
   begin
    next_word <= i_boot_addr[31:2];
   end
  else if (!i_accepted)
   begin
    next_word <= o_fetch_addr[31:2];
   end
  else
   begin
    next_word <= i_redirect_valid ? after_redirect : after_next;
   end
 end

// -----------------------------------------------------------------------------
// Read of the handler table
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    waits_for_table <= 1'b0;
    handler_ready   <= 1'b0;
    handler         <= '0;
   end
  else if (i_redirect_valid)
   begin
    waits_for_table <= i_redirect_vec && !i_table_fault;
    handler_ready   <= 1'b0;
   end
  else if (i_table_word_valid)
   begin
    waits_for_table <= 1'b0;
    handler_ready   <= 1'b1;
    handler         <= i_table_word[31:1];
   end
  else
   begin
    if (i_table_fault) waits_for_table <= 1'b0;
    handler_ready   <= 1'b0;
   end
 end

endmodule
