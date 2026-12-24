// -----------------------------------------------------------------------------
// File   : clic.sv
// Owner  : Eslam Ashraf
// Brief  : Interrupt controller: collects the interrupts and offers the most urgent
// Spec   : WB stage specification, section 2.3
// -----------------------------------------------------------------------------
// Each source has one 32-bit register, at address 4 x number:
//
//   bits    name     meaning
//   0       ip       the interrupt waits. Software can also set or clear it.
//   8       ie       the interrupt is switched on
//   16      shv      1 = jump straight to its own handler
//   17      edge     1 = a rising edge counts, 0 = as long as the line is high
//   31:24   level    how urgent. 0 = never, 255 = the most urgent.
//
// The highest level wins. If two are equal, the higher number wins.
//
// The interrupt lines come from outside and do not know our clock, so they pass two
// flip-flops first. Source 7 is the timer. It uses our clock.
//
// Looking through 64 sources takes longer than the rest of the core has time for. So the
// first half of the search works one cycle ahead, with the values that all registers will
// have in the next cycle (names with _next). Its winners are stored, and the second half
// finishes the search. So no interrupt comes later because of this.
//
// This is the register layout of the core explorer. The team has not chosen a CLIC
// version yet (WB spec, open decision 1).
// -----------------------------------------------------------------------------

module clic
  import wb_pkg::*;
(
  input  logic               i_clk,        // not gated: it must wake the core
  input  logic               i_rst_n,

  // Interrupt lines
  input  logic [63:0]        i_lines,      // line 7 is not used
  input  logic               i_timer_next, // the timer, one cycle ahead

  // Trap unit
  input  logic [7:0]         i_threshold,  // only higher levels may interrupt now
  output logic               o_above,      // one that waits is above the threshold
  output irq_t               o_irq,        // the most urgent one
  input  logic               i_ack,        // this one is taken now
  input  logic [5:0]         i_ack_id,

  // Registers, over APB
  input  logic               i_psel,
  input  logic               i_penable,
  input  logic               i_pwrite,
  input  logic [7:0]         i_paddr,
  input  logic [3:0]         i_pstrb,
  input  logic [31:0]        i_pwdata,
  output logic [31:0]        o_prdata,
  output logic               o_pready
);

localparam int unsigned TIMER_ID = 7;

// The settings of one source
typedef struct packed
{
  logic [7:0]  level;
  logic        edge_triggered;
  logic        shv;
  logic        ie;
} settings_t;

settings_t [63:0] settings;
settings_t [63:0] settings_next;
logic      [63:0] sync_1;
logic      [63:0] sync_2;              // safe to use
logic      [63:0] rising;              // the line was low one cycle ago
logic      [63:0] rising_next;
logic      [63:0] waiting;             // edge-triggered ones that are not taken yet
logic      [63:0] waiting_next;
logic      [63:0] pending;
logic      [63:0] pending_next;

// -----------------------------------------------------------------------------
// 1. The registers
// -----------------------------------------------------------------------------

logic        write;
logic [5:0]  id;
logic [31:0] register;
logic [31:0] new_value;

assign id       = i_paddr[7:2];
assign write    = i_psel && i_penable && i_pwrite;

always_comb
 begin
  register        = 32'd0;
  register[31:24] = settings[id].level;
  register[17]    = settings[id].edge_triggered;
  register[16]    = settings[id].shv;
  register[8]     = settings[id].ie;
  register[0]     = pending[id];
 end

always_comb
 begin
  new_value = register;

  for (int i = 0; i < 4; i++)
   begin
    if (i_pstrb[i]) new_value[8*i +: 8] = i_pwdata[8*i +: 8];
   end
 end

always_comb
 begin
  settings_next = settings;

  if (write)
   begin
    settings_next[id].level          = new_value[31:24];
    settings_next[id].edge_triggered = new_value[17];
    settings_next[id].shv            = new_value[16];
    settings_next[id].ie             = new_value[8];
   end
 end

assign o_prdata = register;
assign o_pready = 1'b1;

// -----------------------------------------------------------------------------
// 2. Which interrupts wait in the next cycle?
// -----------------------------------------------------------------------------

assign rising_next = sync_1 & ~sync_2;

always_comb
 begin
  waiting_next = waiting | rising;

  if (write && i_pstrb[0]) waiting_next[id]       = i_pwdata[0];
  if (i_ack)               waiting_next[i_ack_id] = 1'b0;
 end

always_comb
 begin
  for (int i = 0; i < 64; i++)
   begin
    pending_next[i] = settings_next[i].edge_triggered ? (waiting_next[i] || rising_next[i])
                                                      : sync_1[i];
   end

  pending_next[TIMER_ID] = i_timer_next;
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    settings <= '0;
    sync_1   <= '0;
    sync_2   <= '0;
    rising   <= '0;
    waiting  <= '0;
    pending  <= '0;
   end
  else
   begin
    settings <= settings_next;
    sync_1   <= i_lines;
    sync_2   <= sync_1;
    rising   <= rising_next;
    waiting  <= waiting_next;
    pending  <= pending_next;
   end
 end

// -----------------------------------------------------------------------------
// 3. The most urgent one
// -----------------------------------------------------------------------------
// A tournament with groups of four. The 64 sources play in 16 groups, the 16 winners in
// 4 groups, and the last 4 for the title. All compares of a round happen at the same
// time, so this is much faster than looking at one source after the other.
//
// A source that does not wait, or is switched off, plays with the strength 0.
//
// Rounds 1 and 2 are the half that works one cycle ahead.

typedef struct packed
{
  logic [7:0]  strength;               // its level
  logic [5:0]  id;
  logic        shv;
} player_t;

// If two are equally strong, the higher number wins.
function automatic player_t best_of_4
(
  input player_t p0,
  input player_t p1,
  input player_t p2,
  input player_t p3
);
  logic wins_3;
  logic wins_2;
  logic wins_1;

  wins_3 = (p3.strength >= p2.strength) && (p3.strength >= p1.strength) && (p3.strength >= p0.strength);
  wins_2 = (p2.strength >= p1.strength) && (p2.strength >= p0.strength);
  wins_1 = (p1.strength >= p0.strength);

  if (wins_3)      best_of_4 = p3;
  else if (wins_2) best_of_4 = p2;
  else if (wins_1) best_of_4 = p1;
  else             best_of_4 = p0;
endfunction

player_t [63:0] round_1;
player_t [15:0] round_2;
player_t [3:0]  finalists_next;
player_t [3:0]  finalists;
player_t        winner;

always_comb
 begin
  for (int i = 0; i < 64; i++)
   begin
    round_1[i].strength = (pending_next[i] && settings_next[i].ie) ? settings_next[i].level : 8'd0;
    round_1[i].id       = 6'(i);
    round_1[i].shv      = settings_next[i].shv;
   end

  for (int g = 0; g < 16; g++)
   begin
    round_2[g] = best_of_4(round_1[4*g], round_1[4*g+1], round_1[4*g+2], round_1[4*g+3]);
   end

  for (int g = 0; g < 4; g++)
   begin
    finalists_next[g] = best_of_4(round_2[4*g], round_2[4*g+1], round_2[4*g+2], round_2[4*g+3]);
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    finalists <= '0;
   end
  else
   begin
    finalists <= finalists_next;
   end
 end

assign winner      = best_of_4(finalists[0], finalists[1], finalists[2], finalists[3]);

assign o_irq.valid = (winner.strength != 8'd0);
assign o_irq.level = winner.strength;
assign o_irq.id    = winner.id;
assign o_irq.shv   = winner.shv;

// Is it urgent enough? The answer decides in the same cycle what the whole pipeline does.
// So it does not wait for the final: all four are compared with the threshold.
logic [3:0] above;

always_comb
 begin
  for (int g = 0; g < 4; g++)
   begin
    above[g] = (finalists[g].strength > i_threshold);
   end
 end

assign o_above = |above;

endmodule
