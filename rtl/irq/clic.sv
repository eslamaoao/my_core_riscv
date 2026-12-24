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
// flip-flops first. Source 7 is the timer. It uses our clock and comes in directly.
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
  input  logic               i_timer,

  // Trap unit
  input  logic [7:0]         i_threshold,  // an interrupt needs a higher level than this
  input  logic [7:0]         i_active,     // and than this: level of the one that runs now
  output logic               o_above,      // one that waits is above both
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
settings_t [63:0] settings_next;       // after a write in this cycle

(* ASYNC_REG = "TRUE" *) logic [63:0] sync_1;    // not safe yet, only sync_2 may use it
(* ASYNC_REG = "TRUE" *) logic [63:0] sync_2;    // safe to use

logic      [63:0] sync_old;            // one cycle older, to see an edge
logic      [63:0] rising;
logic      [63:0] waiting;             // edge-triggered ones that are not taken yet
logic      [63:0] pending;

// -----------------------------------------------------------------------------
// 1. Which interrupts wait?
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    sync_1   <= '0;
    sync_2   <= '0;
    sync_old <= '0;
   end
  else
   begin
    sync_1   <= i_lines;
    sync_2   <= sync_1;
    sync_old <= sync_2;
   end
 end

assign rising = sync_2 & ~sync_old;

always_comb
 begin
  for (int i = 0; i < 64; i++)
   begin
    pending[i] = settings[i].edge_triggered ? (waiting[i] || rising[i]) : sync_2[i];
   end

  pending[TIMER_ID] = i_timer;
 end

// -----------------------------------------------------------------------------
// 2. The registers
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

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    settings <= '0;
   end
  else
   begin
    settings <= settings_next;
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    waiting <= '0;
   end
  else
   begin
    waiting <= waiting | rising;

    if (write && i_pstrb[0]) waiting[id]       <= i_pwdata[0];
    if (i_ack)               waiting[i_ack_id] <= 1'b0;
   end
 end

assign o_prdata = register;
assign o_pready = 1'b1;

// -----------------------------------------------------------------------------
// 3. The most urgent one
// -----------------------------------------------------------------------------
// A tournament with groups of four. The 64 sources play in 16 groups, the 16 winners in
// 4 groups, and the last 4 for the title. All compares of a round happen at the same
// time, so this is much faster than looking at one source after the other.
//
// Only sources that wait and are switched on play. If nobody plays in a group, its winner
// has the strength 0.
//
// In round 1 every source plays with the level in its register. These compares are made
// when software writes the register, and round 1 only uses their results. That matters,
// because this path is long: software can read the winner in the same cycle (mnxti).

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

// beats[g][a][b]: in group g, source a is at least as strong as source b
logic [15:0] [3:0] [3:0] beats;

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    beats <= '0;
   end
  else
   begin
    for (int g = 0; g < 16; g++)
     begin
      for (int a = 0; a < 4; a++)
       begin
        for (int b = 0; b < 4; b++)
         begin
          beats[g][a][b] <= (settings_next[4*g+a].level >= settings_next[4*g+b].level);
         end
       end
     end
   end
 end

// Round 1: the best of four sources. p = who plays, w = who wins against whom
function automatic logic [1:0] first_round (input logic [3:0] p, input logic [3:0] [3:0] w);
  if (p[3] && (!p[2] || w[3][2]) && (!p[1] || w[3][1]) && (!p[0] || w[3][0]))
   begin
    first_round = 2'd3;
   end
  else if (p[2] && (!p[1] || w[2][1]) && (!p[0] || w[2][0]))
   begin
    first_round = 2'd2;
   end
  else if (p[1] && (!p[0] || w[1][0]))
   begin
    first_round = 2'd1;
   end
  else
   begin
    first_round = 2'd0;
   end
endfunction

logic    [63:0]       plays;
logic    [15:0] [1:0] best;            // who wins in each group of round 1
player_t [15:0]       round_2;
player_t [3:0]        round_3;
player_t              winner;

always_comb
 begin
  for (int i = 0; i < 64; i++)
   begin
    plays[i] = pending[i] && settings[i].ie;
   end

  for (int g = 0; g < 16; g++)
   begin
    best[g]             = first_round(plays[4*g +: 4], beats[g]);
    round_2[g].strength = (plays[4*g +: 4] != 4'd0) ? settings[4*g + best[g]].level : 8'd0;
    round_2[g].id       = {4'(g), best[g]};
    round_2[g].shv      = settings[4*g + best[g]].shv;
   end

  for (int g = 0; g < 4; g++)
   begin
    round_3[g] = best_of_4(round_2[4*g], round_2[4*g+1], round_2[4*g+2], round_2[4*g+3]);
   end

  winner = best_of_4(round_3[0], round_3[1], round_3[2], round_3[3]);
 end

assign o_irq.valid = (winner.strength != 8'd0);
assign o_irq.level = winner.strength;
assign o_irq.id    = winner.id;
assign o_irq.shv   = winner.shv;

// Is it urgent enough? This decides in the same cycle what the whole pipeline does, so it
// must be fast. Every source is compared with both limits at the same time. The answer is
// the same as for the winner, but it does not wait for the end of the tournament.
logic [63:0] above;

always_comb
 begin
  for (int i = 0; i < 64; i++)
   begin
    above[i] = plays[i] && (settings[i].level > i_threshold) && (settings[i].level > i_active);
   end
 end

assign o_above = |above;

endmodule
