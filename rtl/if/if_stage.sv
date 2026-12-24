// -----------------------------------------------------------------------------
// File   : if_stage.sv
// Owner  : Eslam Ashraf
// Brief  : IF (instruction fetch) stage, top level
// Spec   : IF stage specification
// -----------------------------------------------------------------------------
// IF reads words from memory and gives ID one instruction per cycle. The block
// numbers are those of the spec.
//
//   request side: which word, may we read it, ask for it
//
//     B1 if_next_addr --+--> B2 if_addr_decoder --+--> B4 if_request_ctrl --> B5 ITCM port
//                       +--> B3 pmp_checker ------+             |         --> B6 if_icache
//                                                               |
//   answer side: turn words into instructions                   v
//
//     IF/ID <-- B9 if_rvc_expander <-- B8 if_aligner <-- B7 if_prefetch_fifo
//     (B10)
//
// The two sides work at their own speed. The FIFO between them keeps the words that
// arrive while ID waits.
//
// IF itself never traps. A failed fetch becomes an instruction that carries the
// fault, and it traps when it reaches WB. If a branch jumps over it, nothing happens.
// -----------------------------------------------------------------------------

module if_stage
  import core_pkg::*, if_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,
  input  logic [31:0] i_boot_addr,     // first address after reset

  // Pipeline controller
  input  logic        i_fetch_enable,
  input  logic        i_if_stall,      // hold IF/ID
  input  logic        i_redirect_valid,
  input  logic [31:0] i_redirect_pc,
  input  logic        i_redirect_vec,
  input  logic        i_icache_inv,
  output logic        o_if_idle,
  output logic [31:0] o_if_pc,         // next instruction that will be delivered

  // CSR file
  input  priv_mode_e  i_priv_mode,
  input  pmp_t        i_pmp,

  // ITCM and boot ROM
  output logic        o_itcm_req,
  output logic        o_itcm_rom_sel,  // 1 = boot ROM, 0 = ITCM
  output logic [31:0] o_itcm_addr,
  output logic        o_itcm_kill,     // drop the open answers
  input  logic        i_itcm_gnt,
  input  logic        i_itcm_rvalid,
  input  logic [31:0] i_itcm_rdata,
  input  logic        i_itcm_err,

  // Flash controller: lines for the instruction cache
  output logic        o_refill_req,
  output logic [31:0] o_refill_addr,
  input  logic        i_refill_gnt,
  input  logic        i_refill_rvalid,
  input  logic [31:0] i_refill_rdata,
  input  logic        i_refill_err,

  // To ID: the IF/ID register
  output if_id_t      o_if_id
);

// B1
logic [31:0]  fetch_addr;
logic [31:0]  next_addr;               // the same, if there were no redirect
logic         waits_for_table;
logic         handler_ready;
logic [31:0]  handler_pc;

// B2, B3: for both cases, NEXT and TARGET
logic [1:0] [31:0] check_addr;
logic [1:0]   in_rom;
logic [1:0]   in_itcm;
logic [1:0]   in_flash;
logic [1:0]   allowed;

// B4
logic         accepted;
logic         new_fault;
logic         table_word_valid;
logic         kill;
logic         push;
fetch_word_t  push_word;
logic         target_fault;
fetch_word_t  target_word;

// B6
logic         cache_req;
logic         cache_gnt;
logic         cache_rvalid;
logic [31:0]  cache_rdata;
logic         cache_err;
logic         cache_busy;

// B7
logic [1:0]   fifo_count;
logic         pop;
logic         first_valid;
fetch_word_t  first;
logic         second_valid;
fetch_word_t  second;

// B8, B9
logic         instr_valid;
logic [31:0]  instr_raw;
logic         is_compressed;
logic         fault;
fault_cause_e fault_cause;
logic [31:0]  fault_addr;
logic         fault_vec;
logic [31:0]  instr;
logic         illegal_c;

// B10
if_id_t       if_id;

// =============================================================================
// Request side
// =============================================================================

if_next_addr u_next_addr                                   // B1
(
  .i_clk              (i_clk),
  .i_rst_n            (i_rst_n),
  .i_boot_addr        (i_boot_addr),
  .i_redirect_valid   (i_redirect_valid),
  .i_redirect_pc      (i_redirect_pc),
  .i_redirect_vec     (i_redirect_vec),
  .i_accepted         (accepted),
  .i_new_fault        (new_fault),
  .i_table_word_valid (table_word_valid),
  .i_table_word       (push_word.data),
  .o_fetch_addr       (fetch_addr),
  .o_next_addr        (next_addr),
  .o_waits_for_table  (waits_for_table),
  .o_handler_ready    (handler_ready),
  .o_handler_pc       (handler_pc)
);

// B2 and B3 are here twice, because a redirect comes very late in the cycle. Both possible
// addresses are checked before it is known, and it only has to choose. One check behind the
// choice gives the same answer, but it would be in the slowest path of the whole core.
assign check_addr[NEXT]   = next_addr;
assign check_addr[TARGET] = i_redirect_pc;

generate
  for (genvar c = 0; c < 2; c++)
   begin : g_check
    if_addr_decoder u_addr_decoder                         // B2
    (
      .i_addr     (check_addr[c]),
      .o_in_rom   (in_rom[c]),
      .o_in_itcm  (in_itcm[c]),
      .o_in_flash (in_flash[c])
    );

    pmp_checker u_pmp                                      // B3
    (
      .i_addr      (check_addr[c]),
      .i_priv_mode (i_priv_mode),
      .i_pmp       (i_pmp),
      .i_read      (1'b0),
      .i_write     (1'b0),
      .i_exec      (1'b1),
      .o_allow     (allowed[c])
    );
   end
endgenerate

if_request_ctrl u_request_ctrl                             // B4
(
  .i_clk              (i_clk),
  .i_rst_n            (i_rst_n),
  .i_fetch_enable     (i_fetch_enable),
  .i_redirect_valid   (i_redirect_valid),
  .i_redirect_vec     (i_redirect_vec),
  .o_idle             (o_if_idle),
  .i_waits_for_table  (waits_for_table),
  .i_handler_ready    (handler_ready),
  .o_accepted         (accepted),
  .o_new_fault        (new_fault),
  .o_table_word_valid (table_word_valid),
  .i_in_rom           (in_rom),
  .i_in_itcm          (in_itcm),
  .i_in_flash         (in_flash),
  .i_allowed          (allowed),
  .o_itcm_req         (o_itcm_req),
  .i_itcm_gnt         (i_itcm_gnt),
  .i_itcm_rvalid      (i_itcm_rvalid),
  .i_itcm_rdata       (i_itcm_rdata),
  .i_itcm_err         (i_itcm_err),
  .o_cache_req        (cache_req),
  .i_cache_gnt        (cache_gnt),
  .i_cache_rvalid     (cache_rvalid),
  .i_cache_rdata      (cache_rdata),
  .i_cache_err        (cache_err),
  .i_cache_busy       (cache_busy),
  .o_kill             (kill),
  .i_fifo_count       (fifo_count),
  .o_push             (push),
  .o_push_word        (push_word),
  .o_target_fault     (target_fault),
  .o_target_word      (target_word)
);

assign o_itcm_addr    = fetch_addr;                        // B5
assign o_itcm_rom_sel = in_rom[i_redirect_valid];
assign o_itcm_kill    = kill;

if_icache u_icache                                         // B6
(
  .i_clk           (i_clk),
  .i_rst_n         (i_rst_n),
  .i_req           (cache_req),
  .i_addr          (fetch_addr),
  .i_kill          (kill),
  .o_gnt           (cache_gnt),
  .o_rvalid        (cache_rvalid),
  .o_rdata         (cache_rdata),
  .o_err           (cache_err),
  .o_busy          (cache_busy),
  .i_invalidate    (i_icache_inv),
  .o_refill_req    (o_refill_req),
  .o_refill_addr   (o_refill_addr),
  .i_refill_gnt    (i_refill_gnt),
  .i_refill_rvalid (i_refill_rvalid),
  .i_refill_rdata  (i_refill_rdata),
  .i_refill_err    (i_refill_err)
);

// =============================================================================
// Answer side
// =============================================================================

if_prefetch_fifo u_prefetch_fifo                           // B7
(
  .i_clk          (i_clk),
  .i_rst_n        (i_rst_n),
  .i_clear        (i_redirect_valid),
  .i_target_fault (target_fault),
  .i_target_word  (target_word),
  .i_push         (push),
  .i_push_word    (push_word),
  .i_pop          (pop),
  .o_count        (fifo_count),
  .o_first_valid  (first_valid),
  .o_first        (first),
  .o_second_valid (second_valid),
  .o_second       (second)
);

if_aligner u_aligner                                       // B8
(
  .i_clk            (i_clk),
  .i_rst_n          (i_rst_n),
  .i_boot_addr      (i_boot_addr),
  .i_redirect_valid (i_redirect_valid),
  .i_redirect_pc    (i_redirect_pc),
  .i_handler_ready  (handler_ready),
  .i_handler_pc     (handler_pc),
  .i_stall          (i_if_stall),
  .i_first_valid    (first_valid),
  .i_first          (first),
  .i_second_valid   (second_valid),
  .i_second         (second),
  .o_pop            (pop),
  .o_valid          (instr_valid),
  .o_pc             (o_if_pc),
  .o_instr          (instr_raw),
  .o_is_compressed  (is_compressed),
  .o_fault          (fault),
  .o_fault_cause    (fault_cause),
  .o_fault_addr     (fault_addr),
  .o_fault_vec      (fault_vec)
);

if_rvc_expander u_rvc_expander                             // B9
(
  .i_instr         (instr_raw),
  .i_is_compressed (is_compressed),
  .o_instr         (instr),
  .o_illegal       (illegal_c)
);

// -----------------------------------------------------------------------------
// B10. IF/ID register
// -----------------------------------------------------------------------------
// A redirect beats a stall: the waiting instruction is on the wrong path. When
// valid = 0, the other fields mean nothing.
//
// After a failed fetch there is no instruction. The fault comes late in the cycle, so it
// clears the fields here and does not have to go through the expander.

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    if_id <= '0;
   end
  else if (i_redirect_valid || handler_ready)
   begin
    if_id.valid <= 1'b0;
   end
  else if (!i_if_stall)
   begin
    if_id.valid         <= instr_valid;
    if_id.pc            <= o_if_pc;
    if_id.instr         <= fault ? 32'd0 : instr;
    if_id.instr_orig    <= fault ? 32'd0 : instr_raw;
    if_id.is_compressed <= !fault && is_compressed;
    if_id.illegal_c     <= !fault && illegal_c;
    if_id.fetch_fault   <= fault;
    if_id.fault_addr    <= fault_addr;
    if_id.fault_cause   <= fault_cause;
    if_id.fault_vec     <= fault_vec;
   end
 end

assign o_if_id = if_id;

endmodule
