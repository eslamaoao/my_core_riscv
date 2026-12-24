// -----------------------------------------------------------------------------
// File   : mem_stage.sv
// Owner  : Eslam Ashraf
// Brief  : MEM (memory) stage, top level
// Spec   : MEM stage specification
// -----------------------------------------------------------------------------
// The load/store unit does the work. The rest of the stage is small:
//
//   - choose the value for rd: memory data or the result from EX
//   - send it back to ID for forwarding
//   - add errors of the memory to the exception record
//   - keep everything in the MEM/WB register
//
// Instructions that do not use memory only pass through.
// -----------------------------------------------------------------------------

module mem_stage
  import core_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // From EX: the instruction that is still there, and the EX/MEM register
  input  lsu_req_t    i_lsu_req,
  input  ex_mem_t     i_ex_mem,

  // Back to EX
  output exc_t        o_lsu_exc,
  output lsu_info_t   o_lsu_info,

  // To ID, for forwarding
  output logic        o_mem_reg_write,
  output logic [4:0]  o_mem_rd,
  output logic [31:0] o_mem_result,

  // Pipeline controller
  input  logic        i_ex_kill,
  input  logic        i_ex_flush,
  input  logic        i_mem_wb_bubble, // MEM/WB loads a bubble
  output logic        o_lsu_req_stall,
  output logic        o_lsu_resp_stall,
  output logic        o_lsu_seq_busy,
  output logic        o_mem_exc_valid, // the instruction in MEM traps

  // Trap unit and CSR file
  input  logic        i_clear_reservation,
  input  priv_mode_e  i_priv_mode,
  input  logic        i_mprv,
  input  priv_mode_e  i_mpp,
  input  pmp_t        i_pmp,

  // Data port
  output data_req_t   o_data_req,
  input  data_rsp_t   i_data_rsp,

  // To WB: the MEM/WB register
  output mem_wb_t     o_mem_wb
);

logic [31:0] load_data;
exc_t        lsu_mem_exc;
exc_t        exc;
logic        send;
mem_wb_t     mem_wb_next;
mem_wb_t     mem_wb;

lsu u_lsu
(
  .i_clk               (i_clk),
  .i_rst_n             (i_rst_n),
  .i_req               (i_lsu_req),
  .o_exc               (o_lsu_exc),
  .o_info              (o_lsu_info),
  .i_mem_info          (i_ex_mem.lsu),
  .i_mem_addr          (i_ex_mem.result),
  .o_load_data         (load_data),
  .o_mem_exc           (lsu_mem_exc),
  .i_ex_kill           (i_ex_kill),
  .i_ex_flush          (i_ex_flush),
  .i_clear_reservation (i_clear_reservation),
  .o_req_stall         (o_lsu_req_stall),
  .o_resp_stall        (o_lsu_resp_stall),
  .o_seq_busy          (o_lsu_seq_busy),
  .i_priv_mode         (i_priv_mode),
  .i_mprv              (i_mprv),
  .i_mpp               (i_mpp),
  .i_pmp               (i_pmp),
  .o_data_req          (o_data_req),
  .i_data_rsp          (i_data_rsp)
);

// An exception from an earlier stage wins. Then nothing was sent to memory.
assign exc             = i_ex_mem.exc.valid ? i_ex_mem.exc : lsu_mem_exc;
assign o_mem_exc_valid = exc.valid;

// -----------------------------------------------------------------------------
// Forwarding to ID (MEM spec 3.6)
// -----------------------------------------------------------------------------
// While a load still waits for its data, ID is held, so it never takes a wrong
// value.

assign o_mem_reg_write = i_ex_mem.reg_write && !exc.valid;
assign o_mem_rd        = i_ex_mem.rd;
assign o_mem_result    = (i_ex_mem.wb_sel == WB_SEL_MEM) ? load_data : i_ex_mem.result;

// -----------------------------------------------------------------------------
// MEM/WB register (MEM spec 3.4)
// -----------------------------------------------------------------------------
// It never holds, because WB never makes anybody wait.

assign send = i_ex_mem.valid && !i_mem_wb_bubble;

always_comb
 begin
  // Data
  mem_wb_next.pc         = i_ex_mem.pc;
  mem_wb_next.result     = i_ex_mem.result;
  mem_wb_next.load_data  = load_data;
  mem_wb_next.rd         = i_ex_mem.rd;
  mem_wb_next.wb_sel     = i_ex_mem.wb_sel;

  // What it still has to do
  mem_wb_next.valid      = send;
  mem_wb_next.reg_write  = send && o_mem_reg_write;
  mem_wb_next.csr_status = send && i_ex_mem.csr_status;
  mem_wb_next.sys        = send ? i_ex_mem.sys : '0;
  mem_wb_next.exc        = send ? exc          : NO_EXCEPTION;
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    mem_wb <= MEM_WB_BUBBLE;
   end
  else
   begin
    mem_wb <= mem_wb_next;
   end
 end

assign o_mem_wb = mem_wb;

endmodule
