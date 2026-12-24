// -----------------------------------------------------------------------------
// File   : tb_core_golden.sv
// Owner  : Eslam Ashraf
// Brief  : Compares the whole core with the HTML core explorer in every clock cycle
// -----------------------------------------------------------------------------
// golden_core.js runs programs in the page and writes a file. This testbench runs the
// same programs on the RTL and compares 136 signals in each cycle: all pipeline
// registers, every request to memory, stalls and flushes, traps and CSRs. At the end of
// a program it also compares all registers and the memory.
//
// A difference looks like this. To see it in the page, open the program and go to the
// cycle:
//
//   MISMATCH  "A load across two words", cycle 12
//             ID add x3, x1, x2 | EX lw x5, 2(x4) | MEM -
//             data_req.be    golden 000000000000000c   RTL 0000000000000003
//
// Options:  +golden=<file>
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_core_golden;

// Must be the same as the settings that golden_core.js got
parameter int MUL_LAT            = 1;
parameter int FPU_ADDMUL_LAT     = 1;
parameter int FPU_OTHERS_LAT     = 1;
parameter int FPU_DIVSQRT_CYCLES = 19;

import core_pkg::*;
import ecc_pkg::*;
import memory_map_pkg::*;

// =============================================================================
// The design and the world around it
// =============================================================================

logic        clk = 1'b0;
logic        rst_n = 1'b0;
logic [31:0] boot_addr  = ITCM_BASE;
logic [31:0] mtvec_addr = 32'd0;
logic [63:0] irq_lines  = '0;

logic        refill_req;
logic [31:0] refill_addr;
logic        refill_gnt;
logic        refill_rvalid;
logic [31:0] refill_rdata;

logic [31:0] haddr;
logic [1:0]  htrans;
logic        hwrite;
logic [2:0]  hsize;
logic [31:0] hwdata;
logic [31:0] hrdata;
logic        hready;
logic        hresp;

logic        itcm_corrected;
logic        itcm_failed;
logic [31:0] itcm_error_addr;
logic        dtcm_corrected;
logic        dtcm_failed;
logic [31:0] dtcm_error_addr;

logic        psel_clic;
logic        psel_timer;
logic        penable;
logic        pwrite;
logic [7:0]  paddr;
logic [3:0]  pstrb;
logic [31:0] pwdata;
logic [31:0] prdata;
logic        core_sleep;

always #5 clk = !clk;

rv_rt_top
#(
  .MUL_LAT            (MUL_LAT),
  .FPU_ADDMUL_LAT     (FPU_ADDMUL_LAT),
  .FPU_OTHERS_LAT     (FPU_OTHERS_LAT),
  .FPU_DIVSQRT_CYCLES (FPU_DIVSQRT_CYCLES),
  .ROM_FILE           ("")
)
dut
(
  .i_clk                (clk),
  .i_rst_n              (rst_n),
  .i_boot_addr          (boot_addr),
  .i_mtvec_addr         (mtvec_addr),
  .i_hart_id            (32'd0),
  .i_irq_lines          (irq_lines),
  .o_refill_req         (refill_req),
  .o_refill_addr        (refill_addr),
  .i_refill_gnt         (refill_gnt),
  .i_refill_rvalid      (refill_rvalid),
  .i_refill_rdata       (refill_rdata),
  .i_refill_err         (1'b0),
  .o_haddr              (haddr),
  .o_htrans             (htrans),
  .o_hwrite             (hwrite),
  .o_hsize              (hsize),
  .o_hburst             (),
  .o_hprot              (),
  .o_hmastlock          (),
  .o_hwdata             (hwdata),
  .i_hrdata             (hrdata),
  .i_hready             (hready),
  .i_hresp              (hresp),
  .i_psel_clic          (psel_clic),
  .i_psel_timer         (psel_timer),
  .i_penable            (penable),
  .i_pwrite             (pwrite),
  .i_paddr              (paddr),
  .i_pstrb              (pstrb),
  .i_pwdata             (pwdata),
  .o_prdata             (prdata),
  .o_pready             (),
  .o_itcm_ecc_corrected (itcm_corrected),
  .o_itcm_ecc_failed    (itcm_failed),
  .o_itcm_ecc_addr      (itcm_error_addr),
  .o_dtcm_ecc_corrected (dtcm_corrected),
  .o_dtcm_ecc_failed    (dtcm_failed),
  .o_dtcm_ecc_addr      (dtcm_error_addr),
  .o_core_sleep         (core_sleep)
);

// Rules that must hold in every cycle, see the two files
bind id_stage   id_stage_sva u_sva (.*);
bind rv_rt_core rv_rt_sva    u_sva (.*);

tb_bus_model bus
(
  .i_clk           (clk),
  .i_rst_n         (rst_n),
  .i_haddr         (haddr),
  .i_htrans        (htrans),
  .i_hwrite        (hwrite),
  .i_hsize         (hsize),
  .i_hwdata        (hwdata),
  .o_hrdata        (hrdata),
  .o_hready        (hready),
  .o_hresp         (hresp),
  .o_psel_clic     (psel_clic),
  .o_psel_timer    (psel_timer),
  .o_penable       (penable),
  .o_pwrite        (pwrite),
  .o_paddr         (paddr),
  .o_pstrb         (pstrb),
  .o_pwdata        (pwdata),
  .i_prdata        (prdata),
  .i_refill_req    (refill_req),
  .i_refill_addr   (refill_addr),
  .o_refill_gnt    (refill_gnt),
  .o_refill_rvalid (refill_rvalid),
  .o_refill_rdata  (refill_rdata)
);

// =============================================================================
// Memory access from the testbench
// =============================================================================

`define ITCM_ARRAY dut.u_itcm.u_ram.u_ram.mem
`define ROM_ARRAY  dut.u_itcm.u_rom.mem
`define DTCM_ARRAY dut.u_dtcm.u_ram.u_ram.mem

function automatic void write_word (input logic [31:0] addr, input logic [31:0] data);
 case (region_of(addr))
  REGION_ITCM : `ITCM_ARRAY[addr[16:2]] = ecc_encode(data);
  REGION_DTCM : `DTCM_ARRAY[addr[15:2]] = ecc_encode(data);
  REGION_ROM  : `ROM_ARRAY[addr[14:2]]  = data;
  default     : bus.mem[addr]           = data;
 endcase
endfunction

function automatic logic [31:0] read_word (input logic [31:0] addr);
 ecc_result_t result;

 case (region_of(addr))
  REGION_ITCM : result    = ecc_decode(`ITCM_ARRAY[addr[16:2]]);
  REGION_DTCM : result    = ecc_decode(`DTCM_ARRAY[addr[15:2]]);
  REGION_ROM  : result    = {`ROM_ARRAY[addr[14:2]], 2'b00};
  default     : result    = {bus.read_word(addr), 2'b00};
 endcase
 read_word = result.failed ? 32'hxxxx_xxxx : result.data;
endfunction

// Turns 1 or 2 bits of a stored word around, data or check bits
function automatic void flip_bits (input logic [31:0] addr, input int number);
 logic [CODE_BITS-1:0] mask;
 int                   first;

 first       = $urandom_range(CODE_BITS-1);
 mask        = '0;
 mask[first] = 1'b1;
 if (number == 2) mask[(first + 1 + $urandom_range(CODE_BITS-2)) % CODE_BITS] = 1'b1;

 if (region_of(addr) == REGION_ITCM) `ITCM_ARRAY[addr[16:2]] ^= mask;
 if (region_of(addr) == REGION_DTCM) `DTCM_ARRAY[addr[15:2]] ^= mask;
endfunction

// =============================================================================
// Compare
// =============================================================================

int          file;
string       path;
string       title;
string       comment;
int          cycle;
int          tests       = 0;
int          cycles      = 0;
int          errors      = 0;
int          last_report = -1;
int          n;                        // items read from the file

function automatic void mismatch (input string signal, input logic [63:0] want, input logic [63:0] got);
 errors++;
 if (errors > 40) return;
 if (last_report != cycles)
  begin
   $display("MISMATCH  %s, cycle %0d", title, cycle);
   $display("          %s", comment);
  end
 $display("          %-18s golden %h   RTL %h", signal, want, got);
 last_report = cycles;
endfunction

`define CORE dut.u_core
`define IF   dut.u_core.u_if
`define CSRS dut.u_core.u_wb.u_csr_file

// The same signals in the same order as in golden_core.js. USE is called with the name
// and the signal, once to check the names, once to compare.
`define CSR_LIST(USE) \
 `USE("priv_mode",      `CSRS.priv_mode) \
 `USE("mstatus",        `CSRS.mstatus_value) \
 `USE("mtvec",          {`CSRS.mtvec, 6'b000011}) \
 `USE("mtvt",           {`CSRS.mtvt, 6'b000000}) \
 `USE("mscratch",       `CSRS.mscratch) \
 `USE("mepc",           {`CSRS.mepc, 1'b0}) \
 `USE("mcause",         `CSRS.mcause_value) \
 `USE("mtval",          `CSRS.mtval) \
 `USE("mintthresh",     `CSRS.mintthresh) \
 `USE("active_level",   `CSRS.active_level) \
 `USE("mcounteren",     `CSRS.mcounteren) \
 `USE("mcountinhibit",  `CSRS.mcountinhibit) \
 `USE("frm",            `CSRS.frm) \
 `USE("fflags",         `CSRS.fflags) \
 `USE("pmpcfg0",        `CSRS.pmp.cfg[3:0]) \
 `USE("pmpcfg1",        `CSRS.pmp.cfg[7:4]) \
 `USE("pmpaddr0",       `CSRS.pmp.addr[0]) \
 `USE("pmpaddr1",       `CSRS.pmp.addr[1]) \
 `USE("pmpaddr2",       `CSRS.pmp.addr[2]) \
 `USE("pmpaddr3",       `CSRS.pmp.addr[3]) \
 `USE("pmpaddr4",       `CSRS.pmp.addr[4]) \
 `USE("pmpaddr5",       `CSRS.pmp.addr[5]) \
 `USE("pmpaddr6",       `CSRS.pmp.addr[6]) \
 `USE("pmpaddr7",       `CSRS.pmp.addr[7])

`define SIGNAL_LIST_1(USE) \
 `USE("if_pc",               `CORE.if_pc) \
 `USE("next_word",           {`IF.u_next_addr.next_word, 2'b00}) \
 `USE("fetch_addr",          `IF.fetch_addr) \
 `USE("fifo_count",          `IF.fifo_count) \
 `USE("open",                `IF.u_request_ctrl.open) \
 `USE("stopped",             `IF.u_request_ctrl.stopped) \
 `USE("waits_for_table",     `IF.u_next_addr.waits_for_table) \
 `USE("handler_valid",       (`IF.handler_ready && !`IF.i_redirect_valid)) \
 `USE("itcm_req",            `CORE.o_itcm_req) \
 `USE("cache_req",           `IF.cache_req) \
 `USE("accepted",            `IF.accepted) \
 `USE("new_fault",           `IF.new_fault) \
 `USE("cache_state",         `IF.u_icache.current_state) \
 `USE("instr_valid",         `IF.instr_valid) \
 `USE("if_idle",             `CORE.if_idle) \
 `USE("if_id.valid",         `CORE.if_id.valid) \
 `USE("if_id.pc",            `CORE.if_id.pc) \
 `USE("if_id.instr",         `CORE.if_id.instr) \
 `USE("if_id.instr_orig",    `CORE.if_id.instr_orig) \
 `USE("if_id.is_compressed", `CORE.if_id.is_compressed) \
 `USE("if_id.illegal_c",     `CORE.if_id.illegal_c) \
 `USE("if_id.fetch_fault",   `CORE.if_id.fetch_fault) \
 `USE("if_id.fault_addr",    `CORE.if_id.fault_addr) \
 `USE("if_id.fault_cause",   `CORE.if_id.fault_cause) \
 `USE("if_id.fault_vec",     `CORE.if_id.fault_vec) \
 `USE("id_stall",            `CORE.id_stall) \
 `USE("id_flush",            `CORE.id_flush) \
 `USE("id_halt",             `CORE.id_halt) \
 `USE("id_ex.valid",         `CORE.id_ex.valid) \
 `USE("id_ex.pc",            `CORE.id_ex.pc) \
 `USE("id_ex.rs1_data",      `CORE.id_ex.rs1_data) \
 `USE("id_ex.rs2_data",      `CORE.id_ex.rs2_data) \
 `USE("id_ex.rs3_data",      `CORE.id_ex.rs3_data) \
 `USE("id_ex.imm",           `CORE.id_ex.imm) \
 `USE("id_ex.exc.valid",     `CORE.id_ex.exc.valid) \
 `USE("ex_busy",             `CORE.ex_busy) \
 `USE("ex_result",           `CORE.ex_result) \
 `USE("ex_redirect_valid",   `CORE.ex_redirect_valid) \
 `USE("ex_redirect_pc",      `CORE.ex_redirect_pc) \
 `USE("ex_fence_i",          `CORE.ex_fence_i) \
 `USE("ex_pmp_write",        `CORE.ex_pmp_write) \
 `USE("csr_req.we",          `CORE.csr_req.we) \
 `USE("csr_req.addr",        `CORE.csr_req.addr) \
 `USE("csr_new_value",       `CSRS.new_value) \
 `USE("fflags_we",           `CORE.fflags_we) \
 `USE("fflags",              `CORE.fflags) \
 `USE("ex_stall",            `CORE.ex_stall) \
 `USE("ex_kill",             `CORE.ex_kill) \
 `USE("ex_flush",            `CORE.ex_flush)

`define SIGNAL_LIST_2(USE) \
 `USE("lsu_exc.valid",       `CORE.lsu_exc.valid) \
 `USE("lsu_exc.cause",       `CORE.lsu_exc.cause) \
 `USE("lsu_exc.tval",        `CORE.lsu_exc.tval) \
 `USE("lsu_state",           `CORE.u_mem.u_lsu.u_request_fsm.current_state) \
 `USE("lsu_req_stall",       `CORE.lsu_req_stall) \
 `USE("lsu_resp_stall",      `CORE.lsu_resp_stall) \
 `USE("data_req.req",        dut.data_req.req) \
 `USE("data_req.addr",       dut.data_req.addr) \
 `USE("data_req.we",         dut.data_req.we) \
 `USE("data_req.be",         dut.data_req.be) \
 `USE("data_req.wdata",      dut.data_req.wdata) \
 `USE("data_req.lock",       dut.data_req.lock) \
 `USE("data_rsp.gnt",        dut.data_rsp.gnt) \
 `USE("data_rsp.rvalid",     dut.data_rsp.rvalid) \
 `USE("data_rsp.err",        dut.data_rsp.err) \
 `USE("data_rsp.rdata",      dut.data_rsp.rdata) \
 `USE("reserved",            `CORE.u_mem.u_lsu.reserved) \
 `USE("reserved_word",       `CORE.u_mem.u_lsu.reserved_word) \
 `USE("ex_mem.valid",        `CORE.ex_mem.valid) \
 `USE("ex_mem.pc",           `CORE.ex_mem.pc) \
 `USE("ex_mem.result",       `CORE.ex_mem.result) \
 `USE("ex_mem.reg_write",    `CORE.ex_mem.reg_write) \
 `USE("ex_mem.rd",           `CORE.ex_mem.rd) \
 `USE("ex_mem.exc.valid",    `CORE.ex_mem.exc.valid) \
 `USE("ex_mem.exc.cause",    `CORE.ex_mem.exc.cause) \
 `USE("ex_mem.exc.tval",     `CORE.ex_mem.exc.tval) \
 `USE("mem_exc_valid",       `CORE.mem_exc_valid) \
 `USE("mem_reg_write",       `CORE.mem_reg_write) \
 `USE("mem_result",          `CORE.mem_result) \
 `USE("mem_wb.valid",        `CORE.mem_wb.valid) \
 `USE("mem_wb.pc",           `CORE.mem_wb.pc) \
 `USE("mem_wb.exc.valid",    `CORE.mem_wb.exc.valid) \
 `USE("mem_wb.exc.cause",    `CORE.mem_wb.exc.cause) \
 `USE("mem_wb.exc.tval",     `CORE.mem_wb.exc.tval) \
 `USE("rf_we",               `CORE.rf_we) \
 `USE("rf_rd",               `CORE.rf_rd) \
 `USE("rf_data",             `CORE.rf_data) \
 `USE("trap_valid",          `CORE.trap_valid) \
 `USE("mret_valid",          `CORE.mret_valid) \
 `USE("wfi_valid",           `CORE.wfi_valid)

`define SIGNAL_LIST_3(USE) \
 `USE("irq.valid",           dut.irq.valid) \
 `USE("irq.id",              dut.irq.id) \
 `USE("irq.level",           dut.irq.level) \
 `USE("irq_pending",         `CORE.irq_pending) \
 `USE("irq_wake",            `CORE.irq_wake) \
 `USE("irq_accept",          `CORE.irq_accept) \
 `USE("irq_commit",          `CORE.irq_commit) \
 `USE("ctrl_state",          `CORE.u_ctrl.current_state) \
 `USE("saved_pc",            `CORE.u_ctrl.saved_pc) \
 `USE("if_stall",            `CORE.if_stall) \
 `USE("id_ex_hold",          `CORE.id_ex_hold) \
 `USE("id_ex_bubble",        `CORE.id_ex_bubble) \
 `USE("ex_mem_hold",         `CORE.ex_mem_hold) \
 `USE("ex_mem_bubble",       `CORE.ex_mem_bubble) \
 `USE("mem_wb_bubble",       `CORE.mem_wb_bubble) \
 `USE("redirect_valid",      `CORE.redirect_valid) \
 `USE("redirect_pc",         `CORE.redirect_pc) \
 `USE("redirect_vec",        `CORE.redirect_vec) \
 `USE("fetch_enable",        `CORE.fetch_enable) \
 `USE("core_sleep",          core_sleep) \
 `USE("mcycle",              `CSRS.mcycle) \
 `USE("minstret",            `CSRS.minstret) \
 `USE("mtime",               dut.u_mtimer.mtime)

// 1. Are the names in the file the same?
`define CHECK_NAME(NAME, SIGNAL) \
 n = $fscanf(file, " %s", word); \
 if (word != NAME) $fatal(1, "golden_core.js writes %s where the testbench expects %s", word, NAME);

// 2. Compare one signal. An x in the golden value fits everything, an x from the RTL
//    fits nothing else.
`define COMPARE(NAME, SIGNAL) \
 n = $fscanf(file, " %h", want); \
 if ((64'(SIGNAL) ==? want) !== 1'b1) mismatch(NAME, want, 64'(SIGNAL));

// 3. CSRs: compare with the last line that was read
logic [31:0] csr_want [0:23];

`define COMPARE_CSR(NAME, SIGNAL) \
 if (32'(SIGNAL) !== csr_want[k]) mismatch(NAME, csr_want[k], 32'(SIGNAL)); \
 k++;

task automatic check_names ();
 string word;

 `CSR_LIST(CHECK_NAME)
 `SIGNAL_LIST_1(CHECK_NAME)
 `SIGNAL_LIST_2(CHECK_NAME)
 `SIGNAL_LIST_3(CHECK_NAME)
endtask

task automatic compare_1 ();
 logic [63:0] want;
 `SIGNAL_LIST_1(COMPARE)
endtask

task automatic compare_2 ();
 logic [63:0] want;
 `SIGNAL_LIST_2(COMPARE)
endtask

task automatic compare_3 ();
 logic [63:0] want;
 `SIGNAL_LIST_3(COMPARE)
endtask

// Reports of bit errors to the safety island. The page shows them one cycle earlier, so they
// are compared with the memory: the word at this address must really have that many wrong
// bits. tb_ecc.sv checks that no report is missing.
task automatic check_report (input string name, input region_e region, input logic [31:0] addr,
                             input logic corrected, input logic failed);
 ecc_result_t word;

 if (corrected || failed)
  begin
   if (region == REGION_ITCM) word = ecc_decode(`ITCM_ARRAY[addr[16:2]]);
   else                       word = ecc_decode(`DTCM_ARRAY[addr[15:2]]);

   if (region_of(addr) != region) mismatch({name, " error address"}, region, addr);
   if ({corrected, failed} !== {word.corrected, word.failed})
    begin
     mismatch({name, " error report"}, {word.corrected, word.failed}, {corrected, failed});
    end
  end
endtask

task automatic compare_csrs ();
 int k;
 k = 0;
 `CSR_LIST(COMPARE_CSR)
endtask

// =============================================================================
// Start values. The page can start a program in user mode, or with other CSR values.
// =============================================================================

task automatic read_csrs ();
 for (int k = 0; k < 24; k++) n = $fscanf(file, " %h", csr_want[k]);
endtask

task automatic set_csrs ();
 `CSRS.priv_mode      = priv_mode_e'(csr_want[0][1:0]);
 `CSRS.mie            = csr_want[1][3];
 `CSRS.mpie           = csr_want[1][7];
 `CSRS.mpp            = priv_mode_e'(csr_want[1][12:11]);
 `CSRS.mprv           = csr_want[1][17];
 `CSRS.tw             = csr_want[1][21];
 `CSRS.mtvec          = csr_want[2][31:6];
 `CSRS.mtvt           = csr_want[3][31:6];
 `CSRS.mscratch       = csr_want[4];
 `CSRS.mepc           = csr_want[5][31:1];
 `CSRS.cause_is_irq   = csr_want[6][31];
 `CSRS.previous_level = csr_want[6][23:16];
 `CSRS.cause_code     = csr_want[6][11:0];
 `CSRS.mtval          = csr_want[7];
 `CSRS.mintthresh     = csr_want[8][7:0];
 `CSRS.active_level   = csr_want[9][7:0];
 `CSRS.mcounteren     = csr_want[10][2:0];
 `CSRS.mcountinhibit  = csr_want[11][3:0];
 `CSRS.frm            = csr_want[12][2:0];
 `CSRS.fflags         = csr_want[13][4:0];
 `CSRS.pmp.cfg        = {csr_want[15], csr_want[14]};
 for (int i = 0; i < 8; i++) `CSRS.pmp.addr[i] = csr_want[16+i];
endtask

// =============================================================================
// Run
// =============================================================================

initial
 begin
  string       key;
  logic [31:0] addr;
  logic [31:0] data;
  int          number;

  if (!$value$plusargs("golden=%s", path)) path = "build/core/golden.txt";
  file = $fopen(path, "r");
  if (file == 0) $fatal(1, "cannot open %s: run golden_core.js first", path);

  for (int i = 0; i < ITCM_BYTES/4; i++) `ITCM_ARRAY[i] = ecc_encode(32'd0);
  for (int i = 0; i < DTCM_BYTES/4; i++) `DTCM_ARRAY[i] = ecc_encode(32'd0);
  for (int i = 0; i < ROM_BYTES/4;  i++) `ROM_ARRAY[i]  = 32'd0;

  key = "";
  while (key != "END")
   begin
    n = $fscanf(file, " %s", key);
    if (n != 1) $fatal(1, "%s is not complete", path);

    case (key)
     "NAMES"   : check_names();

     // Prepare a program
     "TEST"    :
      begin
       n     = $fgets(title, file);
       title = title.substr(1, title.len() - 2);
       cycle = 0;
       tests++;
       rst_n     = 1'b0;
       irq_lines = '0;
       bus.switches = 32'd0;
      end
     "SET"     : n = $fscanf(file, " %d %d %d %d", bus.sram_wait, bus.periph_wait, bus.flash_wait, bus.flash_word);
     "BOOT"    : n = $fscanf(file, " %h %h", boot_addr, mtvec_addr);
     "MEM"     :
      begin
       n = $fscanf(file, " %h %h", addr, data);
       write_word(addr, data);
      end
     "GO"      :
      begin
       @(posedge clk);
       #1;
       rst_n = 1'b1;
      end
     "REG"     :
      begin
       n = $fscanf(file, " %h %h", number, data);
       `CORE.u_id.u_regfile.regs[number] = data;
      end
     "CLIC"    :
      begin
       n = $fscanf(file, " %h %h", number, data);
       dut.u_clic.settings[number] = {data[31:24], data[17], data[16], data[8]};
      end
     "CSR"     :
      begin
       read_csrs();
       set_csrs();
      end

     // Something happens in the next cycle
     "IRQ"     :
      begin
       n = $fscanf(file, " %h", number);
       irq_lines[number] = 1'b1;
      end
     "ECC"     :
      begin
       n = $fscanf(file, " %h %d", addr, number);
       flip_bits(addr, number);
      end
     "SWITCH"  : n = $fscanf(file, " %h", bus.switches);

     // One clock cycle
     "S"       : read_csrs();
     "C"       :
      begin
       n = $fscanf(file, " %d", cycle);
       #3;                                                 // everything is stable now
       compare_1();
       compare_2();
       compare_3();
       check_report("ITCM", REGION_ITCM, itcm_error_addr, itcm_corrected, itcm_failed);
       check_report("DTCM", REGION_DTCM, dtcm_error_addr, dtcm_corrected, dtcm_failed);
       n       = $fgets(comment, file);
       comment = (comment.len() > 4) ? comment.substr(3, comment.len() - 2) : "";
       compare_csrs();
       cycles++;
       @(posedge clk);
       #1;
       irq_lines = '0;
      end

     // What is left at the end of a program
     "LASTREG" :
      begin
       n = $fscanf(file, " %h %h", number, data);
       if (`CORE.u_id.u_regfile.regs[number] !== data)
        begin
         mismatch($sformatf("last value of x%0d", number), data, `CORE.u_id.u_regfile.regs[number]);
        end
      end
     "LASTMEM" :
      begin
       n = $fscanf(file, " %h %h", addr, data);
       if (read_word(addr) !== data)
        begin
         mismatch($sformatf("memory %h", addr), data, read_word(addr));
        end
      end
     "END"     : ;
     default   : $fatal(1, "%s: I do not know \"%s\"", path, key);
    endcase
   end

  $display("tb_core_golden: %0d programs, %0d clock cycles compared with the HTML core explorer", tests, cycles);
  $display("tb_core_golden: %s, %0d errors", ((errors == 0) && (cycles > 0)) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
