// -----------------------------------------------------------------------------
// File   : rv_rt_tb_top.sv
// Owner  : Eslam Ashraf
// Brief  : Top of the UVM testbench: the design, the interfaces, and the start of the test
// -----------------------------------------------------------------------------
//   design      rv_rt_top, with its memories, interrupt controller and timer
//   outside     interfaces of the agents, and a bridge from AHB to APB as in a real chip
//   access      the class that lets UVM look into the design
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

`include "uvm_macros.svh"
`include "tb/core/compared_signals.svh"

module rv_rt_tb_top;

import uvm_pkg::*;
import core_pkg::*;
import ecc_pkg::*;
import memory_map_pkg::*;
import probe_pkg::*;
import rv_rt_env_pkg::*;
import rv_rt_test_pkg::*;

parameter int MUL_LAT            = 1;
parameter int FPU_ADDMUL_LAT     = 1;
parameter int FPU_OTHERS_LAT     = 1;
parameter int FPU_DIVSQRT_CYCLES = 19;

// =============================================================================
// Interfaces
// =============================================================================

clk_rst_if clk_rst ();
irq_if     irq     (.clk(clk_rst.clk), .rst_n(clk_rst.rst_n), .cycle(clk_rst.cycle));
ahb_if     ahb     (.clk(clk_rst.clk), .rst_n(clk_rst.rst_n), .cycle(clk_rst.cycle));
flash_if   flash   (.clk(clk_rst.clk), .rst_n(clk_rst.rst_n), .cycle(clk_rst.cycle));
apb_if     apb     (.clk(clk_rst.clk), .rst_n(clk_rst.rst_n));

// =============================================================================
// Bridge to the registers. The APB agent can take its place.
// =============================================================================

logic        bridge_selected;
logic        bridge_ready;
logic [31:0] bridge_data;
logic        psel_clic;
logic        psel_timer;
logic        penable;
logic        pwrite;
logic [7:0]  paddr;
logic [3:0]  pstrb;
logic [31:0] pwdata;
logic [31:0] prdata;
logic        pready;

ahb_to_apb u_bridge
(
  .i_clk        (clk_rst.clk),
  .i_rst_n      (clk_rst.rst_n),
  .i_haddr      (ahb.haddr),
  .i_htrans     (ahb.htrans),
  .i_hwrite     (ahb.hwrite),
  .i_hsize      (ahb.hsize),
  .i_hwdata     (ahb.hwdata),
  .i_hready     (ahb.hready),
  .o_selected   (bridge_selected),
  .o_hreadyout  (bridge_ready),
  .o_hrdata     (bridge_data),
  .o_psel_clic  (psel_clic),
  .o_psel_timer (psel_timer),
  .o_penable    (penable),
  .o_pwrite     (pwrite),
  .o_paddr      (paddr),
  .o_pstrb      (pstrb),
  .o_pwdata     (pwdata),
  .i_prdata     (prdata)
);

assign ahb.hready = bridge_selected ? bridge_ready : ahb.hreadyout;
assign ahb.hresp  = bridge_selected ? 1'b0         : ahb.hrespout;
assign ahb.hrdata = bridge_selected ? bridge_data  : ahb.hrdataout;

assign apb.prdata = prdata;
assign apb.pready = pready;

// =============================================================================
// Design
// =============================================================================

logic [31:0] boot_addr = ITCM_BASE;
logic [31:0] trap_addr = 32'd0;
logic        core_sleep;
logic        itcm_corrected;
logic        itcm_failed;
logic [31:0] itcm_error_addr;
logic        dtcm_corrected;
logic        dtcm_failed;
logic [31:0] dtcm_error_addr;

rv_rt_top
#(
  .MUL_LAT            (MUL_LAT),
  .FPU_ADDMUL_LAT     (FPU_ADDMUL_LAT),
  .FPU_OTHERS_LAT     (FPU_OTHERS_LAT),
  .FPU_DIVSQRT_CYCLES (FPU_DIVSQRT_CYCLES)
)
dut
(
  .i_clk                (clk_rst.clk),
  .i_rst_n              (clk_rst.rst_n),
  .i_boot_addr          (boot_addr),
  .i_mtvec_addr         (trap_addr),
  .i_hart_id            (32'd0),
  .i_irq_lines          (irq.lines),
  .o_refill_req         (flash.request),
  .o_refill_addr        (flash.address),
  .i_refill_gnt         (flash.grant),
  .i_refill_rvalid      (flash.valid),
  .i_refill_rdata       (flash.data),
  .i_refill_err         (flash.error),
  .o_haddr              (ahb.haddr),
  .o_htrans             (ahb.htrans),
  .o_hwrite             (ahb.hwrite),
  .o_hsize              (ahb.hsize),
  .o_hburst             (ahb.hburst),
  .o_hprot              (ahb.hprot),
  .o_hmastlock          (ahb.hmastlock),
  .o_hwdata             (ahb.hwdata),
  .i_hrdata             (ahb.hrdata),
  .i_hready             (ahb.hready),
  .i_hresp              (ahb.hresp),
  .i_psel_clic          (apb.take_over ? apb.psel_clic  : psel_clic),
  .i_psel_timer         (apb.take_over ? apb.psel_timer : psel_timer),
  .i_penable            (apb.take_over ? apb.penable    : penable),
  .i_pwrite             (apb.take_over ? apb.pwrite     : pwrite),
  .i_paddr              (apb.take_over ? apb.paddr      : paddr),
  .i_pstrb              (apb.take_over ? apb.pstrb      : pstrb),
  .i_pwdata             (apb.take_over ? apb.pwdata     : pwdata),
  .o_prdata             (prdata),
  .o_pready             (pready),
  .o_itcm_ecc_corrected (itcm_corrected),
  .o_itcm_ecc_failed    (itcm_failed),
  .o_itcm_ecc_addr      (itcm_error_addr),
  .o_dtcm_ecc_corrected (dtcm_corrected),
  .o_dtcm_ecc_failed    (dtcm_failed),
  .o_dtcm_ecc_addr      (dtcm_error_addr),
  .o_core_sleep         (core_sleep)
);

// Rules that must hold in every cycle, the same as in the other testbench
bind rv_rt_core rv_rt_sva u_sva (.*);

// =============================================================================
// Access to the inside of the design
// =============================================================================

`define ITCM_ARRAY dut.u_itcm.u_ram.u_ram.mem
`define ROM_ARRAY  dut.u_itcm.u_rom.mem
`define DTCM_ARRAY dut.u_dtcm.u_ram.u_ram.mem

`define SET_NAME(NAME, SIGNAL)  names[k] = NAME; k++;
`define SET_VALUE(NAME, SIGNAL) now.value[k] = SIGNAL; k++;

class rv_rt_dut_access extends dut_access;

  function new();
    int k = 0;
    `CSR_LIST(SET_NAME)
    `SIGNAL_LIST_1(SET_NAME)
    `SIGNAL_LIST_2(SET_NAME)
    `SIGNAL_LIST_3(SET_NAME)
  endfunction

  virtual function void sample(probe_cycle now);
    int k = 0;
    `CSR_LIST(SET_VALUE)
    `SIGNAL_LIST_1(SET_VALUE)
    `SIGNAL_LIST_2(SET_VALUE)
    `SIGNAL_LIST_3(SET_VALUE)

    now.if_id          = `CORE.if_id;
    now.id_ex          = `CORE.id_ex;
    now.ex_mem         = `CORE.ex_mem;
    now.mem_wb         = `CORE.mem_wb;
    now.forwarded[0]   = {`CORE.u_id.u_fwd_rs1.hit_ex, `CORE.u_id.u_fwd_rs1.hit_mem, `CORE.u_id.u_fwd_rs1.hit_wb};
    now.forwarded[1]   = {`CORE.u_id.u_fwd_rs2.hit_ex, `CORE.u_id.u_fwd_rs2.hit_mem, `CORE.u_id.u_fwd_rs2.hit_wb};
    now.forwarded[2]   = {`CORE.u_id.u_fwd_rs3.hit_ex, `CORE.u_id.u_fwd_rs3.hit_mem, `CORE.u_id.u_fwd_rs3.hit_wb};
    now.broken_rules   = `CORE.u_mem.u_lsu.u_split.broken;
    now.itcm_corrected = itcm_corrected;
    now.itcm_failed    = itcm_failed;
    now.dtcm_corrected = dtcm_corrected;
    now.dtcm_failed    = dtcm_failed;
    now.itcm_error_address = itcm_error_addr;
    now.dtcm_error_address = dtcm_error_addr;
  endfunction

  virtual function void start_at(logic [31:0] address, logic [31:0] trap_address);
    boot_addr = address;
    trap_addr = trap_address;
  endfunction

  virtual function void clear_memories();
    for (int i = 0; i < ITCM_BYTES/4; i++) `ITCM_ARRAY[i] = ecc_encode(32'd0);
    for (int i = 0; i < DTCM_BYTES/4; i++) `DTCM_ARRAY[i] = ecc_encode(32'd0);
    for (int i = 0; i < ROM_BYTES/4;  i++) `ROM_ARRAY[i]  = 32'd0;
  endfunction

  virtual function void write_word(logic [31:0] address, logic [31:0] data);
    case (region_of(address))
     REGION_ITCM : `ITCM_ARRAY[address[16:2]] = ecc_encode(data);
     REGION_DTCM : `DTCM_ARRAY[address[15:2]] = ecc_encode(data);
     REGION_ROM  : `ROM_ARRAY[address[14:2]]  = data;
     default     : `uvm_fatal("ACCESS", $sformatf("%h is not inside the design", address))
    endcase
  endfunction

  virtual function logic [31:0] read_word(logic [31:0] address);
    ecc_result_t result;

    case (region_of(address))
     REGION_ITCM : result = ecc_decode(`ITCM_ARRAY[address[16:2]]);
     REGION_DTCM : result = ecc_decode(`DTCM_ARRAY[address[15:2]]);
     REGION_ROM  : result = {`ROM_ARRAY[address[14:2]], 2'b00};
     default     : result = {cfg.chip.read(address), 2'b00};
    endcase
    read_word = result.failed ? 32'hxxxx_xxxx : result.data;
  endfunction

  virtual function void flip_bits(logic [31:0] address, int bits);
    logic [CODE_BITS-1:0] mask  = '0;
    int                   first = $urandom_range(CODE_BITS-1);

    mask[first] = 1'b1;
    if (bits == 2) mask[(first + 1 + $urandom_range(CODE_BITS-2)) % CODE_BITS] = 1'b1;

    if (region_of(address) == REGION_ITCM) `ITCM_ARRAY[address[16:2]] ^= mask;
    if (region_of(address) == REGION_DTCM) `DTCM_ARRAY[address[15:2]] ^= mask;
  endfunction

  virtual function void write_register(int number, logic [31:0] data);
    `CORE.u_id.u_regfile.regs[number] = data;
  endfunction

  virtual function logic [31:0] read_register(int number);
    read_register = `CORE.u_id.u_regfile.regs[number];
  endfunction

  virtual function void write_csrs(logic [31:0] csr [probe_pkg::CSRS]);
    `CSRS.priv_mode      = priv_mode_e'(csr[0][1:0]);
    `CSRS.mie            = csr[1][3];
    `CSRS.mpie           = csr[1][7];
    `CSRS.mpp            = priv_mode_e'(csr[1][12:11]);
    `CSRS.mprv           = csr[1][17];
    `CSRS.tw             = csr[1][21];
    `CSRS.mtvec          = csr[2][31:6];
    `CSRS.mtvt           = csr[3][31:6];
    `CSRS.mscratch       = csr[4];
    `CSRS.mepc           = csr[5][31:1];
    `CSRS.cause_is_irq   = csr[6][31];
    `CSRS.previous_level = csr[6][23:16];
    `CSRS.cause_code     = csr[6][11:0];
    `CSRS.mtval          = csr[7];
    `CSRS.mintthresh     = csr[8][7:0];
    `CSRS.active_level   = csr[9][7:0];
    `CSRS.mcounteren     = csr[10][2:0];
    `CSRS.mcountinhibit  = csr[11][3:0];
    `CSRS.frm            = csr[12][2:0];
    `CSRS.fflags         = csr[13][4:0];
    `CSRS.pmp.cfg        = {csr[15], csr[14]};
    for (int i = 0; i < 8; i++) `CSRS.pmp.addr[i] = csr[16+i];
  endfunction

  virtual function void write_interrupt_settings(int number, logic [31:0] data);
    dut.u_clic.settings[number] = {data[31:24], data[17], data[16], data[8]};
  endfunction
endclass

// =============================================================================
// Start
// =============================================================================

rv_rt_env_cfg cfg;

initial
 begin
  rv_rt_dut_access access;
  int              port;

  access = new();
  cfg    = rv_rt_env_cfg::type_id::create("cfg");
  cfg.clk_rst       = clk_rst;
  cfg.apb           = apb;
  cfg.dut           = access;
  cfg.model_options = $sformatf("mulLat=%0d fpuLat=%0d fdivCycles=%0d", MUL_LAT, FPU_ADDMUL_LAT, FPU_DIVSQRT_CYCLES);
  if ($value$plusargs("live=%d", port))
   begin
    cfg.live          = 1;
    cfg.model_options = {cfg.model_options, $sformatf(" live=%0d", port)};
   end

  uvm_config_db #(rv_rt_env_cfg)::set(null, "uvm_test_top", "cfg", cfg);
  uvm_config_db #(virtual irq_if)::set(null, "uvm_test_top.env.irq", "vif", irq);
  uvm_config_db #(virtual ahb_if)::set(null, "uvm_test_top.env.ahb", "vif", ahb);
  uvm_config_db #(virtual flash_if)::set(null, "uvm_test_top.env.flash", "vif", flash);
  uvm_config_db #(virtual apb_if)::set(null, "uvm_test_top.env.apb", "vif", apb);
  run_test();
 end

endmodule
