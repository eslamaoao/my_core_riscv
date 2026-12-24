// -----------------------------------------------------------------------------
// File   : wb_stage.sv
// Owner  : Eslam Ashraf
// Brief  : WB (write-back) stage, top level, with the CSR file and the trap unit
// Spec   : WB stage specification
// -----------------------------------------------------------------------------
// Here an instruction becomes final. It writes its result into the register file,
// or it traps. WB never waits, so it gives the pipeline no stall.
//
//   MEM/WB --+--> result or memory data --> register file, and forwarding to ID
//            |
//            +--> trap_unit --> controller: flush, and where to continue
//                    |  ^
//                    v  |
//                 csr_file <--> CSR instructions, from EX
// -----------------------------------------------------------------------------

module wb_stage
  import core_pkg::*, wb_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,
  input  logic [31:0] i_hart_id,
  input  logic [31:0] i_mtvec_reset,

  // From MEM: the MEM/WB register
  input  mem_wb_t     i_mem_wb,

  // To ID: register file write, also used for forwarding
  output logic        o_rf_we,
  output logic [4:0]  o_rf_rd,
  output logic [31:0] o_rf_data,

  // CSR instruction in EX
  input  csr_req_t    i_csr_req,
  output logic [31:0] o_csr_rdata,
  input  fflags_t     i_fflags,
  input  logic        i_fflags_we,

  // Interrupt controller
  output logic [7:0]  o_threshold,
  output logic [7:0]  o_active_level,
  input  logic        i_irq_above,
  input  irq_t        i_irq,
  output logic        o_irq_ack,
  output logic [5:0]  o_irq_id,

  // Pipeline controller
  output logic        o_trap_valid,
  output logic        o_mret_valid,
  output logic        o_wfi_valid,
  output logic        o_irq_pending,
  output logic        o_irq_wake,
  input  logic        i_irq_accept,
  input  logic        i_irq_commit,
  input  logic [31:0] i_irq_epc,
  input  logic        i_core_sleep,
  output logic [31:0] o_target_pc,
  output logic        o_target_vec,

  // CSR values for the other stages
  output logic        o_clear_reservation,  // LR/SC: a trap is taken, or MRET
  output priv_mode_e  o_priv_mode,
  output logic [2:0]  o_frm,
  output logic        o_mstatus_tw,
  output logic [2:0]  o_mcounteren,
  output logic        o_mprv,
  output priv_mode_e  o_mpp,
  output pmp_t        o_pmp
);

trap_update_t update;
trap_csrs_t   trap_csrs;

// -----------------------------------------------------------------------------
// Write-back
// -----------------------------------------------------------------------------

assign o_rf_we   = i_mem_wb.reg_write;
assign o_rf_rd   = i_mem_wb.rd;
assign o_rf_data = (i_mem_wb.wb_sel == WB_SEL_MEM) ? i_mem_wb.load_data : i_mem_wb.result;

// -----------------------------------------------------------------------------
// Traps and CSRs
// -----------------------------------------------------------------------------

trap_unit u_trap_unit
(
  .i_clk          (i_clk),
  .i_rst_n        (i_rst_n),
  .i_mem_wb       (i_mem_wb),
  .i_priv_mode    (o_priv_mode),
  .i_csrs         (trap_csrs),
  .o_update       (update),
  .o_threshold    (o_threshold),
  .o_active_level (o_active_level),
  .i_irq_above    (i_irq_above),
  .i_irq          (i_irq),
  .o_irq_ack      (o_irq_ack),
  .o_irq_id       (o_irq_id),
  .o_trap_valid   (o_trap_valid),
  .o_mret_valid   (o_mret_valid),
  .o_wfi_valid    (o_wfi_valid),
  .o_irq_pending  (o_irq_pending),
  .o_irq_wake     (o_irq_wake),
  .i_irq_accept   (i_irq_accept),
  .i_irq_commit   (i_irq_commit),
  .i_irq_epc      (i_irq_epc),
  .o_target_pc    (o_target_pc),
  .o_target_vec   (o_target_vec)
);

csr_file u_csr_file
(
  .i_clk         (i_clk),
  .i_rst_n       (i_rst_n),
  .i_hart_id     (i_hart_id),
  .i_mtvec_reset (i_mtvec_reset),
  .i_req         (i_csr_req),
  .o_rdata       (o_csr_rdata),
  .i_fflags      (i_fflags),
  .i_fflags_we   (i_fflags_we),
  .i_update      (update),
  .o_trap_csrs   (trap_csrs),
  .i_irq         (i_irq),
  .i_retire      (i_mem_wb.valid && !o_trap_valid),
  .i_core_sleep  (i_core_sleep),
  .o_priv_mode   (o_priv_mode),
  .o_frm         (o_frm),
  .o_mstatus_tw  (o_mstatus_tw),
  .o_mcounteren  (o_mcounteren),
  .o_mprv        (o_mprv),
  .o_mpp         (o_mpp),
  .o_pmp         (o_pmp)
);

assign o_clear_reservation = update.enter || update.leave;

endmodule
