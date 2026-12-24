// -----------------------------------------------------------------------------
// File   : if_icache.sv
// Owner  : Eslam Ashraf
// Brief  : Block B6: instruction cache for code in the external flash
// Spec   : IF stage specification, section 10
// -----------------------------------------------------------------------------
// The flash needs about 160 cycles for 8 words. The cache keeps the last ones that
// were used, so a loop in flash runs at full speed after its first round.
//
//   4 KB, 2 ways, 64 sets, lines of 8 words (32 bytes)
//
//   address   31           11 10      5 4     2 1 0
//            [     tag       |   set   | word  |   ]
//
// A set has two places (ways) for a line, and a tag that tells which line is there.
//
//   hit    one of the two tags matches: the word is there in the next cycle
//   miss   fetch the whole line, replace the way that was not used for longer
//
// Every word and every tag has a parity bit. If it is wrong, the access counts as a
// miss, and the line comes again from the flash.
// -----------------------------------------------------------------------------

module if_icache
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // Request controller (B4)
  input  logic        i_req,
  input  logic [31:0] i_addr,
  input  logic        i_kill,          // drop the open answer. IF ignores an answer that
                                       // comes in this cycle
  output logic        o_gnt,
  output logic        o_rvalid,
  output logic [31:0] o_rdata,
  output logic        o_err,
  output logic        o_busy,          // a line is being fetched

  input  logic        i_invalidate,    // FENCE.I: forget everything

  // Flash controller: one request gives 8 words
  output logic        o_refill_req,
  output logic [31:0] o_refill_addr,
  input  logic        i_refill_gnt,
  input  logic        i_refill_rvalid,
  input  logic [31:0] i_refill_rdata,
  input  logic        i_refill_err
);

localparam int unsigned SETS = 64;

typedef enum logic [2:0]
{
  IDLE,
  LOOKUP,                              // tags and data are here: hit or miss?
  REFILL_REQ,                          // ask the flash for the line
  REFILL,                              // the 8 words arrive
  RESPOND                              // give the word that was asked for
} state_e;

state_e      current_state;
state_e      next_state;

logic [31:0] addr;                     // of the request that is being served
logic        killed;                   // nobody wants its answer any more
logic        victim;                   // way that gets the new line
logic [2:0]  count;                    // words that have arrived
logic [31:0] wanted_word;
logic        line_error;               // the flash reported an error
logic        invalidate_later;

logic [1:0] [SETS-1:0] valid;
logic       [SETS-1:0] older;          // way that was not used for longer

logic [5:0]  set;
logic [20:0] tag;
logic        accept;
logic        last_word;

assign set       = addr[10:5];
assign tag       = addr[31:11];
assign accept    = i_req && o_gnt;
assign last_word = (current_state == REFILL) && i_refill_rvalid && (count == 3'd7);

// -----------------------------------------------------------------------------
// 1. The memories, one pair for each way
// -----------------------------------------------------------------------------
// A lookup reads both ways at the same time. Only a refill writes.

logic [1:0] [32:0] data_out;           // {parity, word}
logic [1:0] [21:0] tag_out;            // {parity, tag}
logic [1:0]        tag_match;
logic [1:0]        word_ok;

generate
  for (genvar w = 0; w < 2; w++)
   begin : g_way
    logic fill;                        // this way gets the new line

    assign fill = (current_state == REFILL) && i_refill_rvalid && (victim == 1'(w));

    ram_1rw #(.WIDTH(33), .WORDS(512)) u_data
    (
      .i_clk   (i_clk),
      .i_en    (accept || fill),
      .i_we    (fill),
      .i_addr  (fill ? {set, count} : i_addr[10:2]),
      .i_wdata ({^i_refill_rdata, i_refill_rdata}),
      .o_rdata (data_out[w])
    );

    ram_1rw #(.WIDTH(22), .WORDS(SETS)) u_tag
    (
      .i_clk   (i_clk),
      .i_en    (accept || (fill && last_word)),
      .i_we    (fill && last_word),
      .i_addr  (fill ? set : i_addr[10:5]),
      .i_wdata ({^tag, tag}),
      .o_rdata (tag_out[w])
    );

    assign tag_match[w] = valid[w][set] && (tag_out[w] == {^tag, tag});
    assign word_ok[w]   = !(^data_out[w]);                 // even parity
   end
endgenerate

// -----------------------------------------------------------------------------
// 2. Hit or miss?
// -----------------------------------------------------------------------------

logic hit_way;
logic hit;
logic miss_victim;

assign hit_way = !tag_match[0];
assign hit     = (tag_match[0] || tag_match[1]) && word_ok[hit_way];

// Replace a line with a parity error first, then an empty way, then the older line.
always_comb
 begin
  if (tag_match != 2'b00)  miss_victim = hit_way;
  else if (!valid[0][set]) miss_victim = 1'b0;
  else if (!valid[1][set]) miss_victim = 1'b1;
  else                     miss_victim = older[set];
 end

// -----------------------------------------------------------------------------
// 3. State machine
// -----------------------------------------------------------------------------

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
     if (accept)       next_state = LOOKUP;
     else              next_state = IDLE;
    end
   LOOKUP :
    begin
     if (!hit)         next_state = REFILL_REQ;
     else if (accept)  next_state = LOOKUP;
     else              next_state = IDLE;
    end
   REFILL_REQ :
    begin
     if (i_refill_gnt) next_state = REFILL;
     else              next_state = REFILL_REQ;
    end
   REFILL :
    begin
     if (last_word)    next_state = RESPOND;
     else              next_state = REFILL;
    end
   RESPOND :
    begin
     next_state = IDLE;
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
  o_gnt        = 1'b0;
  o_rvalid     = 1'b0;
  o_rdata      = data_out[hit_way][31:0];
  o_err        = 1'b0;
  o_busy       = 1'b0;
  o_refill_req = 1'b0;

  case (current_state)
   IDLE :
    begin
     o_gnt        = 1'b1;
    end
   LOOKUP :
    begin
     o_gnt        = hit;                                   // the next one can follow
     o_rvalid     = hit && !killed;
    end
   REFILL_REQ :
    begin
     o_busy       = 1'b1;
     o_refill_req = 1'b1;
    end
   REFILL :
    begin
     o_busy       = 1'b1;
    end
   RESPOND :
    begin
     o_busy       = 1'b1;
     o_rvalid     = !killed;
     o_rdata      = wanted_word;
     o_err        = line_error;
    end
   default : ;
  endcase
 end

assign o_refill_addr = {addr[31:5], 5'd0};

// -----------------------------------------------------------------------------
// 4. The request, and the line that arrives
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    addr        <= '0;
    killed      <= 1'b0;
    victim      <= 1'b0;
    count       <= 3'd0;
    wanted_word <= '0;
    line_error  <= 1'b0;
   end
  else
   begin
    if (accept)
     begin
      addr   <= i_addr;
      killed <= 1'b0;                  // i_kill only means older requests
     end
    else if (i_kill)
     begin
      killed <= 1'b1;
     end

    if (current_state == LOOKUP)
     begin
      victim     <= miss_victim;
      count      <= 3'd0;
      line_error <= 1'b0;
     end
    else if ((current_state == REFILL) && i_refill_rvalid)
     begin
      count      <= count + 3'd1;
      line_error <= line_error || i_refill_err;

      if (count == addr[4:2]) wanted_word <= i_refill_rdata;
     end
   end
 end

// -----------------------------------------------------------------------------
// 5. Which lines are valid, and which way is older
// -----------------------------------------------------------------------------
// FENCE.I during a refill: the new line may already be out of date. It is not marked
// valid, and everything is cleared at the end.

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    valid            <= '0;
    older            <= '0;
    invalidate_later <= 1'b0;
   end
  else
   begin
    case (current_state)
     LOOKUP :
      begin
       if (hit)          older[set] <= !hit_way;
       if (i_invalidate) valid      <= '0;
      end
     REFILL_REQ :
      begin
       valid[victim][set] <= 1'b0;
       if (i_invalidate) invalidate_later <= 1'b1;
      end
     REFILL :
      begin
       if (i_invalidate) invalidate_later <= 1'b1;

       if (last_word)
        begin
         valid[victim][set] <= !line_error && !i_refill_err && !invalidate_later && !i_invalidate;
         older[set]         <= !victim;
        end
      end
     RESPOND :
      begin
       if (i_invalidate || invalidate_later) valid <= '0;
       invalidate_later <= 1'b0;
      end
     default :                                             // IDLE
      begin
       if (i_invalidate) valid <= '0;
      end
    endcase
   end
 end

endmodule
