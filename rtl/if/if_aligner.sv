// -----------------------------------------------------------------------------
// File   : if_aligner.sv
// Owner  : Eslam Ashraf
// Brief  : Block B8: cuts one instruction out of the fetched words, and keeps the PC
// Spec   : IF stage specification, section 12
// -----------------------------------------------------------------------------
// Instructions are 16 or 32 bits long, and a 32-bit one can start in the middle of a
// word. The two lowest bits tell the length: 11 = 32 bits, anything else = 16 bits.
//
//   PC in the lower half       first word                      word used up?
//     32-bit instruction       [ instruction        ]          yes
//     16-bit instruction       [ next    ][ instr.  ]          no
//
//   PC in the upper half       second word        first word
//     16-bit instruction                          [ instr.  ][ used ]     yes
//     32-bit instruction       [ ... ][ part 2 ]  [ part 1  ][ used ]     yes, the first
//
// In the last case the instruction waits until the second word is there.
//
// A failed fetch is also delivered, as an instruction that only carries the fault.
// After that nothing more is delivered until the trap redirects IF.
// -----------------------------------------------------------------------------

module if_aligner
  import if_pkg::*;
(
  input  logic         i_clk,
  input  logic         i_rst_n,
  input  logic [31:0]  i_boot_addr,

  // Jumps
  input  logic         i_redirect_valid,
  input  logic [31:0]  i_redirect_pc,
  input  logic         i_handler_valid,
  input  logic [31:0]  i_handler_pc,

  input  logic         i_stall,         // ID cannot take an instruction

  // The two oldest words (B7)
  input  logic         i_first_valid,
  input  fetch_word_t  i_first,
  input  logic         i_second_valid,
  input  fetch_word_t  i_second,
  output logic         o_pop,           // the first word is used up

  // The instruction
  output logic         o_valid,
  output logic [31:0]  o_pc,
  output logic [31:0]  o_instr,         // as fetched. 16-bit: in the lower half
  output logic         o_is_compressed,
  output logic         o_fault,         // there is no instruction, the fetch failed
  output fault_cause_e o_fault_cause,
  output logic [31:0]  o_fault_addr,
  output logic         o_fault_vec
);

logic [31:0] pc;
logic [31:0] pc_plus_2;
logic [31:0] pc_plus_4;
logic        stopped;                  // a fault was delivered
logic        jump;
logic        upper;                    // the instruction starts in the upper half
logic [15:0] half;                     // its first 16 bits
logic        is_long;                  // 32 bits
logic        needs_second;
logic        fault_first;
logic        fault_second;
logic        uses_up;
logic        advance;

assign jump         = i_redirect_valid || i_handler_valid;

// -----------------------------------------------------------------------------
// 1. Find the instruction
// -----------------------------------------------------------------------------

assign upper        = pc[1];
assign half         = upper ? i_first.data[31:16] : i_first.data[15:0];
assign is_long      = (half[1:0] == 2'b11);
assign needs_second = upper && is_long && !i_first.fault;

assign fault_first  = i_first.fault;
assign fault_second = needs_second && i_second.fault;

assign o_valid      = i_first_valid && (!needs_second || i_second_valid) && !stopped && !jump;

// -----------------------------------------------------------------------------
// 2. Deliver it
// -----------------------------------------------------------------------------

assign o_pc            = pc;
assign o_fault         = fault_first || fault_second;
assign o_fault_cause   = fault_first ? i_first.cause : i_second.cause;
assign o_fault_vec     = fault_first ? i_first.vec   : i_second.vec;
assign o_fault_addr    = fault_first ? pc : pc_plus_2;
assign o_is_compressed = !is_long;

always_comb
 begin
  if (!is_long)
   begin
    o_instr = {16'd0, half};
   end
  else
   begin
    o_instr = upper ? {i_second.data[15:0], half} : i_first.data;
   end
 end

// -----------------------------------------------------------------------------
// 3. Move on when ID takes it
// -----------------------------------------------------------------------------

assign advance = o_valid && !i_stall;
assign uses_up = o_fault || upper || is_long;
assign o_pop   = advance && uses_up;

assign pc_plus_2 = pc + 32'd2;
assign pc_plus_4 = pc + 32'd4;

// The boot address is loaded with the clock during reset, see if_next_addr.sv.
always_ff @(posedge i_clk)
 begin
  if (!i_rst_n)
   begin
    pc <= i_boot_addr;
   end
  else if (i_redirect_valid)
   begin
    pc <= i_redirect_pc;
   end
  else if (i_handler_valid)
   begin
    pc <= i_handler_pc;
   end
  else if (advance && !o_fault)
   begin
    pc <= is_long ? pc_plus_4 : pc_plus_2;
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    stopped <= 1'b0;
   end
  else if (jump)
   begin
    stopped <= 1'b0;
   end
  else if (advance && o_fault)
   begin
    stopped <= 1'b1;
   end
 end

endmodule
