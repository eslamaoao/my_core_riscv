// -----------------------------------------------------------------------------
// File   : pipeline_ctrl.sv
// Owner  : Eslam Ashraf
// Brief  : Decides in every cycle who moves, who waits, what is thrown away and
//          where IF continues
// Spec   : Pipeline controller specification
// -----------------------------------------------------------------------------
// The stages only report what they need. This block is the only one that stops,
// flushes or redirects, so two stages can never disagree.
//
//   Reason                         IF/ID   ID/EX    EX/MEM   MEM/WB
//   load-use, status CSR           hold    bubble   moves    moves
//   divide or float is busy        hold    hold     bubble   moves
//   memory did not take a request  hold    hold     bubble   moves
//   memory answer is late          hold    hold     hold     bubble
//
// If there are several reasons, the lowest line of the table decides.
//
// State machine:
//
//   RUN        normal work. A branch goes to IF in the same cycle.
//   REDIRECT   one cycle after a trap, an MRET or a new protection rule. The CSRs
//              have their new values now, so IF checks its fetch with them.
//   IRQ_DRAIN  an interrupt is accepted. MEM and WB finish their instructions.
//   SLEEP      after WFI
// -----------------------------------------------------------------------------

module pipeline_ctrl
  import core_pkg::*;
(
  input  logic        i_clk,           // not gated while the core sleeps
  input  logic        i_rst_n,

  // The pipeline registers
  input  if_id_t      i_if_id,
  input  id_ex_t      i_id_ex,
  input  ex_mem_t     i_ex_mem,
  input  mem_wb_t     i_mem_wb,

  // IF
  input  logic [31:0] i_if_pc,         // next instruction that IF will deliver
  input  logic        i_if_idle,       // no fetch is open
  output logic        o_if_stall,      // hold the PC and IF/ID
  output logic        o_fetch_enable,
  output logic        o_icache_inv,    // FENCE.I: empty the instruction cache
  output logic        o_redirect_valid,
  output logic [31:0] o_redirect_pc,
  output logic        o_redirect_vec,  // the address is an entry of the handler table

  // ID
  input  logic        i_id_stall,      // load-use, or EX is busy
  output logic        o_id_flush,      // throw away the instruction in ID
  output logic        o_id_halt,       // wait for a status CSR instruction
  output logic        o_id_ex_hold,
  output logic        o_id_ex_bubble,

  // EX
  input  logic        i_ex_busy,
  input  logic        i_ex_redirect_valid,  // taken branch or jump
  input  logic [31:0] i_ex_redirect_pc,
  input  logic        i_ex_fence_i,
  input  logic        i_ex_pmp_write,
  output logic        o_ex_stall,      // it cannot leave EX, because of the memory
  output logic        o_ex_flush,      // throw away the instruction in EX
  output logic        o_ex_kill,       // it may not change anything
  output logic        o_ex_mem_hold,
  output logic        o_ex_mem_bubble,

  // MEM
  input  logic        i_lsu_req_stall, // the instruction in EX waits for the memory
  input  logic        i_lsu_resp_stall,// the instruction in MEM waits for its answer
  input  logic        i_lsu_seq_busy,  // a started sequence must not be cut
  input  logic        i_mem_exc_valid, // the instruction in MEM traps
  output logic        o_mem_wb_bubble,

  // WB and trap unit
  input  logic        i_trap_valid,
  input  logic        i_mret_valid,
  input  logic        i_wfi_valid,
  input  logic        i_irq_pending,
  input  logic        i_irq_wake,
  output logic        o_irq_accept,
  output logic        o_irq_commit,
  output logic [31:0] o_irq_epc,
  input  logic [31:0] i_target_pc,
  input  logic        i_target_vec,

  output logic        o_core_sleep     // the core clock may stop
);

typedef enum logic [1:0]
{
  RUN,
  REDIRECT,
  IRQ_DRAIN,
  SLEEP
} state_e;

state_e      current_state;
state_e      next_state;
logic [31:0] saved_pc;                 // where to continue, if not at a trap handler
logic        use_saved;

logic        hold_mem;
logic        hold_ex;
logic        hold_id;
logic        mem_stops;
logic        wb_stops;
logic        commit_flush;
logic [31:0] oldest_pc;

// =============================================================================
// 1. Who waits? (spec 4.1 and 4.2)
// =============================================================================

// A status CSR changes how the next instructions are decoded. They wait in ID until
// it has left WB.
assign o_id_halt  = (i_id_ex.valid  && i_id_ex.ctrl.csr_status) ||
                    (i_ex_mem.valid && i_ex_mem.csr_status)     ||
                    (i_mem_wb.valid && i_mem_wb.csr_status);

assign hold_mem   = i_lsu_resp_stall;
assign hold_ex    = i_lsu_resp_stall || i_lsu_req_stall || i_ex_busy;
assign hold_id    = hold_ex || i_id_stall || o_id_halt;

assign o_if_stall = hold_id;                               // a redirect wins inside IF
assign o_ex_stall = i_lsu_resp_stall || i_lsu_req_stall;

// =============================================================================
// 2. What may not happen any more? (spec 4.3)
// =============================================================================
// If an older instruction traps, or if the program does not continue behind it, the
// instruction in EX must not change anything. It is thrown away a little later.

assign mem_stops  = i_ex_mem.valid && (i_mem_exc_valid || (i_ex_mem.sys != '0));
assign wb_stops   = i_mem_wb.valid && (i_mem_wb.exc.valid || (i_mem_wb.sys != '0));
assign o_ex_kill  = mem_stops || wb_stops;

// =============================================================================
// 3. Interrupts (spec 6.1)
// =============================================================================
// EX and ID are thrown away and run again after the interrupt. MEM and WB finish,
// because the instruction in MEM may already have used a memory or a device.

assign o_irq_accept = i_irq_pending &&
                      (((current_state == RUN) && !i_lsu_seq_busy && !o_ex_kill) ||
                       (current_state == SLEEP));

assign o_irq_commit = (current_state == IRQ_DRAIN) && !i_ex_mem.valid && !i_trap_valid;
assign o_irq_epc    = saved_pc;

// The oldest instruction that is thrown away
always_comb
 begin
  if (i_id_ex.valid)      oldest_pc = i_id_ex.pc;
  else if (i_if_id.valid) oldest_pc = i_if_id.pc;
  else                    oldest_pc = i_if_pc;
 end

// =============================================================================
// 4. Flush, hold and bubble (spec 4.2 and 5.2)
// =============================================================================

assign commit_flush    = i_trap_valid || i_mret_valid || i_wfi_valid;

assign o_ex_flush      = commit_flush || o_irq_accept;
assign o_id_flush      = (current_state != RUN) || commit_flush || o_irq_accept ||
                         i_ex_redirect_valid || i_ex_fence_i || i_ex_pmp_write;

assign o_id_ex_hold    = hold_ex && !o_id_flush;
assign o_id_ex_bubble  = o_id_flush || (!hold_ex && (i_id_stall || o_id_halt));
assign o_ex_mem_hold   = hold_mem && !commit_flush;
assign o_ex_mem_bubble = commit_flush || (!hold_mem && (hold_ex || o_ex_flush));
assign o_mem_wb_bubble = commit_flush || hold_mem;

// =============================================================================
// 5. State machine (spec 6)
// =============================================================================

// state transition
always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    current_state <= RUN;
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
   RUN :
    begin
     if (i_trap_valid || i_mret_valid) next_state = REDIRECT;
     else if (i_wfi_valid)             next_state = SLEEP;
     else if (o_irq_accept)            next_state = IRQ_DRAIN;
     else if (i_ex_pmp_write)          next_state = REDIRECT;
     else                              next_state = RUN;
    end
   IRQ_DRAIN :
    begin
     // An older instruction can still trap. Its exception comes first, and the
     // interrupt stays pending.
     if (i_trap_valid || o_irq_commit) next_state = REDIRECT;
     else                              next_state = IRQ_DRAIN;
    end
   SLEEP :
    begin
     if (o_irq_accept)                 next_state = IRQ_DRAIN;
     else if (i_irq_wake)              next_state = REDIRECT;
     else                              next_state = SLEEP;
    end
   REDIRECT :
    begin
     next_state = RUN;
    end
   default :
    begin
     next_state = RUN;
    end
  endcase
 end

// output logic
always_comb
 begin
  // RUN: branches, jumps and FENCE.I go to IF in the same cycle. The valid bit comes
  // late, and the address does not wait for it.
  o_redirect_valid = i_ex_redirect_valid || i_ex_fence_i;
  o_redirect_pc    = i_id_ex.ctrl.fence_i ? i_id_ex.pc_link : i_ex_redirect_pc;
  o_redirect_vec   = 1'b0;
  o_fetch_enable   = 1'b1;
  o_core_sleep     = 1'b0;

  case (current_state)
   REDIRECT :
    begin
     o_redirect_valid = 1'b1;
     o_redirect_pc    = use_saved ? saved_pc : i_target_pc;
     o_redirect_vec   = i_target_vec && !use_saved;
    end
   SLEEP :
    begin
     o_fetch_enable   = 1'b0;
     o_core_sleep     = i_if_idle && !i_id_ex.valid;
    end
   default : ;
  endcase
 end

assign o_icache_inv = i_ex_fence_i;

// The address to continue at, when it is not a trap handler
always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    saved_pc  <= 32'd0;
    use_saved <= 1'b0;
   end
  else if (i_trap_valid || i_mret_valid)
   begin
    use_saved <= 1'b0;
   end
  else if (i_wfi_valid)
   begin
    saved_pc  <= i_mem_wb.pc + 32'd4;                      // after the WFI
    use_saved <= 1'b1;
   end
  else if (o_irq_accept)
   begin
    // In SLEEP the address after the WFI is already saved.
    if (current_state == RUN) saved_pc <= oldest_pc;
    use_saved <= 1'b0;
   end
  else if (i_ex_pmp_write)
   begin
    saved_pc  <= i_id_ex.pc_link;                          // the next instruction
    use_saved <= 1'b1;
   end
 end

endmodule
