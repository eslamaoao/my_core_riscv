// -----------------------------------------------------------------------------
// File   : rv_rt_core.sv
// Owner  : Eslam Ashraf
// Brief  : RV-RT core: the five pipeline stages and their controller
// Spec   : README, section 6
// -----------------------------------------------------------------------------
// RV32IMAC + Zfinx + Zicsr + Zifencei, machine and user mode, 5 stages, in order.
//
//            +----+  IF/ID  +----+  ID/EX  +----+  EX/MEM  +-----+  MEM/WB  +----+
//   code --->| IF |========>| ID |========>| EX |=========>| MEM |=========>| WB |
//            +----+         +----+         +----+          +-----+          +----+
//              ^              ^ ^ ^           |               |                |
//              |              | | +-----------+ forwarding    |                |
//              |              | +-----------------------------+                |
//              |              +------------------------------------------------+
//              |
//            +---------------------------------------------------------------------+
//            | pipeline_ctrl: who waits, what is thrown away, where IF continues   |
//            +---------------------------------------------------------------------+
//
// The memories are outside. rv_rt_top.sv adds them, the interrupt controller and the
// bridge to the bus.
// -----------------------------------------------------------------------------

module rv_rt_core
  import core_pkg::*, wb_pkg::*;
#(
  parameter int unsigned MUL_LAT            = 1,     // see ex_stage.sv
  parameter int unsigned FPU_ADDMUL_LAT     = 1,
  parameter int unsigned FPU_OTHERS_LAT     = 1,
  parameter int unsigned FPU_DIVSQRT_CYCLES = 19
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,         // active low, for 2 clock cycles or more,
                                       // released synchronously

  // Fixed values
  input  logic [31:0] i_boot_addr,     // first address after reset
  input  logic [31:0] i_mtvec_addr,    // trap handler after reset
  input  logic [31:0] i_hart_id,

  // ITCM and boot ROM, for IF
  output logic        o_itcm_req,
  output logic        o_itcm_rom_sel,
  output logic [31:0] o_itcm_addr,
  output logic        o_itcm_kill,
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

  // Data port
  output data_req_t   o_data_req,
  input  data_rsp_t   i_data_rsp,

  // Interrupt controller
  output logic [7:0]  o_threshold,     // an interrupt needs a higher level than this
  output logic [7:0]  o_active_level,  // and than this
  input  logic        i_irq_above,     // one that waits is above both
  input  irq_t        i_irq,           // the most urgent one
  output logic        o_irq_ack,
  output logic [5:0]  o_irq_id,

  output logic        o_core_sleep     // the clock of the core may stop
);

// The four pipeline registers
if_id_t      if_id;
id_ex_t      id_ex;
ex_mem_t     ex_mem;
mem_wb_t     mem_wb;

// IF
logic        if_stall;
logic        fetch_enable;
logic        icache_inv;
logic        redirect_valid;
logic [31:0] redirect_pc;
logic        redirect_vec;
logic        if_idle;
logic [31:0] if_pc;

// ID
logic        id_stall;
logic        id_flush;
logic        id_halt;
logic        id_ex_hold;
logic        id_ex_bubble;

// EX
logic [31:0] ex_result;
logic        ex_busy;
logic        ex_stall;                 // only for the tests: EX needs just one part of it
logic        ex_flush;
logic        ex_kill;
logic        ex_mem_hold;
logic        ex_mem_bubble;
logic        ex_redirect_valid;
logic [31:0] ex_redirect_pc;
logic        ex_fence_i;
logic        ex_pmp_write;
csr_req_t    csr_req;
logic [31:0] csr_rdata;
fflags_t     fflags;
logic        fflags_we;

// Load/store unit
lsu_req_t    lsu_req;
exc_t        lsu_exc;
lsu_info_t   lsu_info;
logic        lsu_req_stall;
logic        lsu_resp_stall;
logic        lsu_seq_busy;

// MEM
logic        mem_reg_write;
logic [4:0]  mem_rd;
logic [31:0] mem_result;
logic        mem_exc_valid;
logic        mem_wb_bubble;

// WB
logic        rf_we;
logic [4:0]  rf_rd;
logic [31:0] rf_data;
logic        trap_valid;
logic        mret_valid;
logic        wfi_valid;
logic        irq_pending;
logic        irq_wake;
logic        irq_accept;
logic        irq_commit;
logic [31:0] irq_epc;
logic [31:0] target_pc;
logic        target_vec;
logic        clear_reservation;

// CSR values
priv_mode_e  priv_mode;
logic [2:0]  frm;
logic        mstatus_tw;
logic [2:0]  mcounteren;
logic        mprv;
priv_mode_e  mpp;
pmp_t        pmp;

// =============================================================================
// IF: fetch
// =============================================================================

if_stage u_if
(
  .i_clk            (i_clk),
  .i_rst_n          (i_rst_n),
  .i_boot_addr      (i_boot_addr),
  .i_fetch_enable   (fetch_enable),
  .i_if_stall       (if_stall),
  .i_redirect_valid (redirect_valid),
  .i_redirect_pc    (redirect_pc),
  .i_redirect_vec   (redirect_vec),
  .i_icache_inv     (icache_inv),
  .o_if_idle        (if_idle),
  .o_if_pc          (if_pc),
  .i_priv_mode      (priv_mode),
  .i_pmp            (pmp),
  .o_itcm_req       (o_itcm_req),
  .o_itcm_rom_sel   (o_itcm_rom_sel),
  .o_itcm_addr      (o_itcm_addr),
  .o_itcm_kill      (o_itcm_kill),
  .i_itcm_gnt       (i_itcm_gnt),
  .i_itcm_rvalid    (i_itcm_rvalid),
  .i_itcm_rdata     (i_itcm_rdata),
  .i_itcm_err       (i_itcm_err),
  .o_refill_req     (o_refill_req),
  .o_refill_addr    (o_refill_addr),
  .i_refill_gnt     (i_refill_gnt),
  .i_refill_rvalid  (i_refill_rvalid),
  .i_refill_rdata   (i_refill_rdata),
  .i_refill_err     (i_refill_err),
  .o_if_id          (if_id)
);

// =============================================================================
// ID: decode, read registers
// =============================================================================

id_stage u_id
(
  .i_clk           (i_clk),
  .i_rst_n         (i_rst_n),
  .i_if_id         (if_id),
  .i_ex_result     (ex_result),
  .i_ex_busy       (ex_busy),
  .i_mem_reg_write (mem_reg_write),
  .i_mem_rd        (mem_rd),
  .i_mem_result    (mem_result),
  .i_wb_we         (rf_we),
  .i_wb_rd         (rf_rd),
  .i_wb_data       (rf_data),
  .i_flush         (id_flush),
  .i_halt          (id_halt),
  .i_id_ex_hold    (id_ex_hold),
  .i_id_ex_bubble  (id_ex_bubble),
  .i_priv_mode     (priv_mode),
  .i_frm           (frm),
  .i_mstatus_tw    (mstatus_tw),
  .i_mcounteren    (mcounteren),
  .o_id_stall      (id_stall),
  .o_id_ex         (id_ex)
);

// =============================================================================
// EX: calculate, decide branches
// =============================================================================

ex_stage
#(
  .MUL_LAT            (MUL_LAT),
  .FPU_ADDMUL_LAT     (FPU_ADDMUL_LAT),
  .FPU_OTHERS_LAT     (FPU_OTHERS_LAT),
  .FPU_DIVSQRT_CYCLES (FPU_DIVSQRT_CYCLES)
)
u_ex
(
  .i_clk            (i_clk),
  .i_rst_n          (i_rst_n),
  .i_id_ex          (id_ex),
  .o_ex_result      (ex_result),
  .o_ex_busy        (ex_busy),
  .i_mem_waits      (lsu_resp_stall),
  .i_ex_flush       (ex_flush),
  .i_ex_kill        (ex_kill),
  .i_id_ex_hold     (id_ex_hold),
  .i_ex_mem_hold    (ex_mem_hold),
  .i_ex_mem_bubble  (ex_mem_bubble),
  .o_redirect_valid (ex_redirect_valid),
  .o_redirect_pc    (ex_redirect_pc),
  .o_fence_i        (ex_fence_i),
  .o_pmp_write      (ex_pmp_write),
  .o_lsu_req        (lsu_req),
  .i_lsu_exc        (lsu_exc),
  .i_lsu_info       (lsu_info),
  .o_csr_req        (csr_req),
  .i_csr_rdata      (csr_rdata),
  .o_fflags         (fflags),
  .o_fflags_we      (fflags_we),
  .o_ex_mem         (ex_mem)
);

// =============================================================================
// MEM: loads, stores and atomics
// =============================================================================

mem_stage u_mem
(
  .i_clk               (i_clk),
  .i_rst_n             (i_rst_n),
  .i_lsu_req           (lsu_req),
  .i_ex_mem            (ex_mem),
  .o_lsu_exc           (lsu_exc),
  .o_lsu_info          (lsu_info),
  .o_mem_reg_write     (mem_reg_write),
  .o_mem_rd            (mem_rd),
  .o_mem_result        (mem_result),
  .i_ex_kill           (ex_kill),
  .i_ex_flush          (ex_flush),
  .i_mem_wb_bubble     (mem_wb_bubble),
  .o_lsu_req_stall     (lsu_req_stall),
  .o_lsu_resp_stall    (lsu_resp_stall),
  .o_lsu_seq_busy      (lsu_seq_busy),
  .o_mem_exc_valid     (mem_exc_valid),
  .i_clear_reservation (clear_reservation),
  .i_priv_mode         (priv_mode),
  .i_mprv              (mprv),
  .i_mpp               (mpp),
  .i_pmp               (pmp),
  .o_data_req          (o_data_req),
  .i_data_rsp          (i_data_rsp),
  .o_mem_wb            (mem_wb)
);

// =============================================================================
// WB: write the result, take traps, CSRs
// =============================================================================

wb_stage u_wb
(
  .i_clk               (i_clk),
  .i_rst_n             (i_rst_n),
  .i_hart_id           (i_hart_id),
  .i_mtvec_reset       (i_mtvec_addr),
  .i_mem_wb            (mem_wb),
  .o_rf_we             (rf_we),
  .o_rf_rd             (rf_rd),
  .o_rf_data           (rf_data),
  .i_csr_req           (csr_req),
  .o_csr_rdata         (csr_rdata),
  .i_fflags            (fflags),
  .i_fflags_we         (fflags_we),
  .o_threshold         (o_threshold),
  .o_active_level      (o_active_level),
  .i_irq_above         (i_irq_above),
  .i_irq               (i_irq),
  .o_irq_ack           (o_irq_ack),
  .o_irq_id            (o_irq_id),
  .o_trap_valid        (trap_valid),
  .o_mret_valid        (mret_valid),
  .o_wfi_valid         (wfi_valid),
  .o_irq_pending       (irq_pending),
  .o_irq_wake          (irq_wake),
  .i_irq_accept        (irq_accept),
  .i_irq_commit        (irq_commit),
  .i_irq_epc           (irq_epc),
  .i_core_sleep        (o_core_sleep),
  .o_target_pc         (target_pc),
  .o_target_vec        (target_vec),
  .o_clear_reservation (clear_reservation),
  .o_priv_mode         (priv_mode),
  .o_frm               (frm),
  .o_mstatus_tw        (mstatus_tw),
  .o_mcounteren        (mcounteren),
  .o_mprv              (mprv),
  .o_mpp               (mpp),
  .o_pmp               (pmp)
);

// =============================================================================
// Pipeline controller
// =============================================================================

pipeline_ctrl u_ctrl
(
  .i_clk               (i_clk),
  .i_rst_n             (i_rst_n),
  .i_if_id             (if_id),
  .i_id_ex             (id_ex),
  .i_ex_mem            (ex_mem),
  .i_mem_wb            (mem_wb),
  .i_if_pc             (if_pc),
  .i_if_idle           (if_idle),
  .o_if_stall          (if_stall),
  .o_fetch_enable      (fetch_enable),
  .o_icache_inv        (icache_inv),
  .o_redirect_valid    (redirect_valid),
  .o_redirect_pc       (redirect_pc),
  .o_redirect_vec      (redirect_vec),
  .i_id_stall          (id_stall),
  .o_id_flush          (id_flush),
  .o_id_halt           (id_halt),
  .o_id_ex_hold        (id_ex_hold),
  .o_id_ex_bubble      (id_ex_bubble),
  .i_ex_busy           (ex_busy),
  .i_ex_redirect_valid (ex_redirect_valid),
  .i_ex_redirect_pc    (ex_redirect_pc),
  .i_ex_fence_i        (ex_fence_i),
  .i_ex_pmp_write      (ex_pmp_write),
  .o_ex_stall          (ex_stall),
  .o_ex_flush          (ex_flush),
  .o_ex_kill           (ex_kill),
  .o_ex_mem_hold       (ex_mem_hold),
  .o_ex_mem_bubble     (ex_mem_bubble),
  .i_lsu_req_stall     (lsu_req_stall),
  .i_lsu_resp_stall    (lsu_resp_stall),
  .i_lsu_seq_busy      (lsu_seq_busy),
  .i_mem_exc_valid     (mem_exc_valid),
  .o_mem_wb_bubble     (mem_wb_bubble),
  .i_trap_valid        (trap_valid),
  .i_mret_valid        (mret_valid),
  .i_wfi_valid         (wfi_valid),
  .i_irq_pending       (irq_pending),
  .i_irq_wake          (irq_wake),
  .o_irq_accept        (irq_accept),
  .o_irq_commit        (irq_commit),
  .o_irq_epc           (irq_epc),
  .i_target_pc         (target_pc),
  .i_target_vec        (target_vec),
  .o_core_sleep        (o_core_sleep)
);

endmodule
