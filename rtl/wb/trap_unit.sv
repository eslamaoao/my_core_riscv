// -----------------------------------------------------------------------------
// File   : trap_unit.sv
// Owner  : Eslam Ashraf
// Brief  : Decides which trap is taken, and where the program continues
// Spec   : WB stage specification, sections 2.2, 2.3 and 2.5
// -----------------------------------------------------------------------------
// Exceptions are found in IF, ID, EX and MEM, but they are taken only here, when
// the instruction reaches WB. All older instructions are then finished, and no
// younger one has changed anything. So the oldest exception always wins, without
// extra logic.
//
// Interrupts belong to no instruction. The controller first empties the pipeline:
//
//   irq_pending --> irq_accept     the controller throws away EX and younger.
//                                  Number and level are stored here.
//               --> irq_commit     MEM and WB are empty: enter the interrupt
//
// If the interrupt line goes away in between, the stored interrupt is still taken.
// So mcause and the handler always belong together.
// -----------------------------------------------------------------------------

module trap_unit
  import core_pkg::*, wb_pkg::*;
(
  input  logic         i_clk,
  input  logic         i_rst_n,

  // The instruction in WB
  input  mem_wb_t      i_mem_wb,

  // CSR file
  input  priv_mode_e   i_priv_mode,
  input  trap_csrs_t   i_csrs,
  output trap_update_t o_update,

  // Interrupt controller
  output logic [7:0]   o_threshold,    // only higher levels may interrupt now
  input  logic         i_irq_above,    // one that waits is above the threshold
  input  irq_t         i_irq,          // the most urgent one
  output logic         o_irq_ack,      // this interrupt is taken now
  output logic [5:0]   o_irq_id,

  // Pipeline controller
  output logic         o_trap_valid,   // the instruction in WB traps
  output logic         o_mret_valid,
  output logic         o_wfi_valid,
  output logic         o_irq_pending,  // an interrupt may be taken
  output logic         o_irq_wake,     // reason enough to wake up from WFI
  input  logic         i_irq_accept,
  input  logic         i_irq_commit,
  input  logic [31:0]  i_irq_epc,      // first instruction that did not finish

  // Where to continue. Valid from the cycle after the trap or MRET.
  output logic [31:0]  o_target_pc,
  output logic         o_target_vec    // the target is an entry of the handler table
);

irq_t        accepted;                 // the interrupt that is being entered
logic [31:0] trap_handler;
exc_cause_e  cause;

// -----------------------------------------------------------------------------
// 1. What does the instruction in WB do?
// -----------------------------------------------------------------------------
// An exception always wins. An MRET that is illegal must not return.

assign o_trap_valid = i_mem_wb.valid && (i_mem_wb.exc.valid || i_mem_wb.sys.ecall ||
                                         i_mem_wb.sys.ebreak);
assign o_mret_valid = i_mem_wb.valid && i_mem_wb.sys.mret && !i_mem_wb.exc.valid;
assign o_wfi_valid  = i_mem_wb.valid && i_mem_wb.sys.wfi  && !i_mem_wb.exc.valid;

always_comb
 begin
  if (i_mem_wb.exc.valid)         cause = i_mem_wb.exc.cause;
  else if (i_mem_wb.sys.ebreak)   cause = EXC_BREAKPOINT;
  else if (i_priv_mode == PRIV_M) cause = EXC_ECALL_M;
  else                            cause = EXC_ECALL_U;
 end

// -----------------------------------------------------------------------------
// 2. May an interrupt be taken?
// -----------------------------------------------------------------------------
// User mode can never block an interrupt. Machine mode can: with mstatus.MIE, with
// the threshold, or because it already handles one that is at least as urgent.

always_comb
 begin
  if (i_priv_mode != PRIV_M)
   begin
    o_threshold = 8'd0;
   end
  else if (i_csrs.mintthresh > i_csrs.active_level)
   begin
    o_threshold = i_csrs.mintthresh;
   end
  else
   begin
    o_threshold = i_csrs.active_level;
   end
 end

assign o_irq_wake    = i_irq_above;
assign o_irq_pending = o_irq_wake && ((i_priv_mode != PRIV_M) || i_csrs.mie);

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    accepted <= '0;
   end
  else if (i_irq_accept)
   begin
    accepted <= i_irq;
   end
 end

assign o_irq_ack = i_irq_commit;
assign o_irq_id  = accepted.id;

// -----------------------------------------------------------------------------
// 3. Update of the CSRs
// -----------------------------------------------------------------------------
// The controller never commits an interrupt together with an exception or an MRET.

always_comb
 begin
  o_update.enter  = o_trap_valid || i_irq_commit;
  o_update.is_irq = i_irq_commit;
  o_update.cause  = i_irq_commit ? {6'd0, accepted.id} : {7'd0, cause};
  o_update.epc    = i_irq_commit ? i_irq_epc : i_mem_wb.pc;
  o_update.tval   = i_mem_wb.exc.valid ? i_mem_wb.exc.tval : 32'd0;
  o_update.level  = accepted.level;
  o_update.leave  = o_mret_valid;
 end

// -----------------------------------------------------------------------------
// 4. Where the program continues
// -----------------------------------------------------------------------------
// A vectored interrupt gives the address of its entry in the handler table. IF
// reads the address of the handler from there.

assign trap_handler = i_csrs.mtvec;

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    o_target_pc  <= 32'd0;
    o_target_vec <= 1'b0;
   end
  else if (o_trap_valid)
   begin
    o_target_pc  <= trap_handler;
    o_target_vec <= 1'b0;
   end
  else if (o_mret_valid)
   begin
    o_target_pc  <= i_csrs.mepc;
    o_target_vec <= 1'b0;
   end
  else if (i_irq_commit)
   begin
    o_target_pc  <= accepted.shv ? (i_csrs.mtvt + {24'd0, accepted.id, 2'b00}) : trap_handler;
    o_target_vec <= accepted.shv;
   end
 end

endmodule
