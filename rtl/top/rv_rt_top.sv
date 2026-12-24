// -----------------------------------------------------------------------------
// File   : rv_rt_top.sv
// Owner  : Eslam Ashraf
// Brief  : The core with its private memories, interrupt controller and timer
// Spec   : README sections 6 and 9, MEM stage specification 2.5
// -----------------------------------------------------------------------------
// This is the block that goes into a chip. Everything with a fixed time is inside:
//
//                +--------------------------------------------------------+
//                |   +---------+  code   +-----------------+              |
//                |   |         |<--------| itcm + boot ROM |<--+          |
//   refill <-----|---|  core   |         +-----------------+   |          |
//   (flash)      |   |         |  data   +-----------+         |          |
//                |   |         |-------->| data_demux|---------+          |
//                |   +---------+         +-----------+---> dtcm           |
//                |        ^                          +---> obi_to_ahb ----|--> AHB-Lite
//                |        | interrupt                                     |
//   lines -------|----> clic <---- mtimer                                 |
//                |        ^           ^                                   |
//                +--------|-----------|-----------------------------------+
//                         +-- APB ----+   their registers, from the bus
//
// The chip around it needs: SRAM and peripherals on the AHB-Lite bus, a controller for
// the external flash, and a bridge from AHB to APB for the registers of the interrupt
// controller and the timer.
// -----------------------------------------------------------------------------

module rv_rt_top
  import core_pkg::*, wb_pkg::*;
#(
  parameter int unsigned MUL_LAT            = 1,     // see ex_stage.sv
  parameter int unsigned FPU_ADDMUL_LAT     = 1,
  parameter int unsigned FPU_OTHERS_LAT     = 1,
  parameter int unsigned FPU_DIVSQRT_CYCLES = 19,
  parameter int unsigned BUS_TIMEOUT        = 16,    // see obi_to_ahb.sv
  parameter              ROM_FILE           = "fw/boot/boot_rom.hex"
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,         // active low, for 2 clock cycles or more,
                                       // released synchronously

  // Fixed values
  input  logic [31:0] i_boot_addr,     // first address after reset
  input  logic [31:0] i_mtvec_addr,    // trap handler after reset
  input  logic [31:0] i_hart_id,

  // Interrupts from outside. Line 7 is not used, it is the timer.
  input  logic [63:0] i_irq_lines,

  // Flash controller: one request gives a line of 8 words
  output logic        o_refill_req,
  output logic [31:0] o_refill_addr,
  input  logic        i_refill_gnt,
  input  logic        i_refill_rvalid,
  input  logic [31:0] i_refill_rdata,
  input  logic        i_refill_err,

  // AHB-Lite master: SRAM, flash data and peripherals
  output logic [31:0] o_haddr,
  output logic [1:0]  o_htrans,
  output logic        o_hwrite,
  output logic [2:0]  o_hsize,
  output logic [2:0]  o_hburst,
  output logic [3:0]  o_hprot,
  output logic        o_hmastlock,
  output logic [31:0] o_hwdata,
  input  logic [31:0] i_hrdata,
  input  logic        i_hready,
  input  logic        i_hresp,

  // APB slave: registers of the interrupt controller and the timer
  input  logic        i_psel_clic,
  input  logic        i_psel_timer,
  input  logic        i_penable,
  input  logic        i_pwrite,
  input  logic [7:0]  i_paddr,
  input  logic [3:0]  i_pstrb,
  input  logic [31:0] i_pwdata,
  output logic [31:0] o_prdata,
  output logic        o_pready,

  // Memory errors, to the safety island. One pulse for each event.
  output logic        o_itcm_ecc_corrected,
  output logic        o_itcm_ecc_failed,
  output logic [31:0] o_itcm_ecc_addr,
  output logic        o_dtcm_ecc_corrected,
  output logic        o_dtcm_ecc_failed,
  output logic [31:0] o_dtcm_ecc_addr,

  output logic        o_core_sleep     // the clock of the core may stop
);

// Code
logic        itcm_req;
logic        itcm_rom_sel;
logic [31:0] itcm_addr;
logic        itcm_gnt;
logic        itcm_rvalid;
logic [31:0] itcm_rdata;
logic        itcm_err;

// Data
data_req_t   data_req;
data_rsp_t   data_rsp;
data_req_t   dtcm_req;
data_rsp_t   dtcm_rsp;
data_req_t   itcm_data_req;
logic        itcm_data_rom_sel;
data_rsp_t   itcm_data_rsp;
data_req_t   bus_req;
data_rsp_t   bus_rsp;

// Interrupts
logic [7:0]  threshold;
logic [7:0]  active_level;
logic        irq_above;
irq_t        irq;
logic        irq_ack;
logic [5:0]  irq_id;
logic        timer_irq;
logic [31:0] clic_prdata;
logic        clic_pready;
logic [31:0] timer_prdata;
logic        timer_pready;

// =============================================================================
// Core
// =============================================================================

rv_rt_core
#(
  .MUL_LAT            (MUL_LAT),
  .FPU_ADDMUL_LAT     (FPU_ADDMUL_LAT),
  .FPU_OTHERS_LAT     (FPU_OTHERS_LAT),
  .FPU_DIVSQRT_CYCLES (FPU_DIVSQRT_CYCLES)
)
u_core
(
  .i_clk           (i_clk),
  .i_rst_n         (i_rst_n),
  .i_boot_addr     (i_boot_addr),
  .i_mtvec_addr    (i_mtvec_addr),
  .i_hart_id       (i_hart_id),
  .o_itcm_req      (itcm_req),
  .o_itcm_rom_sel  (itcm_rom_sel),
  .o_itcm_addr     (itcm_addr),
  .o_itcm_kill     (),                 // only for a memory that needs more than one cycle
  .i_itcm_gnt      (itcm_gnt),
  .i_itcm_rvalid   (itcm_rvalid),
  .i_itcm_rdata    (itcm_rdata),
  .i_itcm_err      (itcm_err),
  .o_refill_req    (o_refill_req),
  .o_refill_addr   (o_refill_addr),
  .i_refill_gnt    (i_refill_gnt),
  .i_refill_rvalid (i_refill_rvalid),
  .i_refill_rdata  (i_refill_rdata),
  .i_refill_err    (i_refill_err),
  .o_data_req      (data_req),
  .i_data_rsp      (data_rsp),
  .o_threshold     (threshold),
  .o_active_level  (active_level),
  .i_irq_above     (irq_above),
  .i_irq           (irq),
  .o_irq_ack       (irq_ack),
  .o_irq_id        (irq_id),
  .o_core_sleep    (o_core_sleep)
);

// =============================================================================
// Memories with a fixed time
// =============================================================================

data_demux u_data_demux
(
  .i_req          (data_req),
  .o_rsp          (data_rsp),
  .o_dtcm_req     (dtcm_req),
  .i_dtcm_rsp     (dtcm_rsp),
  .o_itcm_req     (itcm_data_req),
  .o_itcm_rom_sel (itcm_data_rom_sel),
  .i_itcm_rsp     (itcm_data_rsp),
  .o_bus_req      (bus_req),
  .i_bus_rsp      (bus_rsp)
);

itcm #(.ROM_FILE(ROM_FILE)) u_itcm
(
  .i_clk           (i_clk),
  .i_rst_n         (i_rst_n),
  .i_if_req        (itcm_req),
  .i_if_rom_sel    (itcm_rom_sel),
  .i_if_addr       (itcm_addr),
  .o_if_gnt        (itcm_gnt),
  .o_if_rvalid     (itcm_rvalid),
  .o_if_rdata      (itcm_rdata),
  .o_if_err        (itcm_err),
  .i_lsu_req       (itcm_data_req),
  .i_lsu_rom_sel   (itcm_data_rom_sel),
  .o_lsu_rsp       (itcm_data_rsp),
  .o_ecc_corrected (o_itcm_ecc_corrected),
  .o_ecc_failed    (o_itcm_ecc_failed),
  .o_ecc_addr      (o_itcm_ecc_addr)
);

dtcm u_dtcm
(
  .i_clk           (i_clk),
  .i_rst_n         (i_rst_n),
  .i_req           (dtcm_req),
  .o_rsp           (dtcm_rsp),
  .o_ecc_corrected (o_dtcm_ecc_corrected),
  .o_ecc_failed    (o_dtcm_ecc_failed),
  .o_ecc_addr      (o_dtcm_ecc_addr)
);

// =============================================================================
// Bus
// =============================================================================

obi_to_ahb #(.TIMEOUT(BUS_TIMEOUT)) u_bridge
(
  .i_clk       (i_clk),
  .i_rst_n     (i_rst_n),
  .i_req       (bus_req),
  .o_rsp       (bus_rsp),
  .o_haddr     (o_haddr),
  .o_htrans    (o_htrans),
  .o_hwrite    (o_hwrite),
  .o_hsize     (o_hsize),
  .o_hburst    (o_hburst),
  .o_hprot     (o_hprot),
  .o_hmastlock (o_hmastlock),
  .o_hwdata    (o_hwdata),
  .i_hrdata    (i_hrdata),
  .i_hready    (i_hready),
  .i_hresp     (i_hresp)
);

// =============================================================================
// Interrupts
// =============================================================================

clic u_clic
(
  .i_clk       (i_clk),
  .i_rst_n     (i_rst_n),
  .i_lines     (i_irq_lines),
  .i_timer     (timer_irq),
  .i_threshold (threshold),
  .i_active    (active_level),
  .o_above     (irq_above),
  .o_irq       (irq),
  .i_ack       (irq_ack),
  .i_ack_id    (irq_id),
  .i_psel      (i_psel_clic),
  .i_penable   (i_penable),
  .i_pwrite    (i_pwrite),
  .i_paddr     (i_paddr),
  .i_pstrb     (i_pstrb),
  .i_pwdata    (i_pwdata),
  .o_prdata    (clic_prdata),
  .o_pready    (clic_pready)
);

mtimer u_mtimer
(
  .i_clk     (i_clk),
  .i_rst_n   (i_rst_n),
  .o_irq     (timer_irq),
  .i_psel    (i_psel_timer),
  .i_penable (i_penable),
  .i_pwrite  (i_pwrite),
  .i_paddr   (i_paddr[3:0]),
  .i_pstrb   (i_pstrb),
  .i_pwdata  (i_pwdata),
  .o_prdata  (timer_prdata),
  .o_pready  (timer_pready)
);

assign o_prdata = i_psel_timer ? timer_prdata : clic_prdata;
assign o_pready = i_psel_timer ? timer_pready : clic_pready;

endmodule
