// -----------------------------------------------------------------------------
// File   : compared_signals.svh
// Owner  : Eslam Ashraf
// Brief  : The signals that must be the same in the RTL and in the HTML core explorer
// -----------------------------------------------------------------------------
// The testbench that includes this file has the design with the name "dut", and a signal
// "core_sleep". core_model.js has the same list for the page. The order must be the same.
//
// USE is a macro. It is called with the name and the signal, for every signal in the list.
// -----------------------------------------------------------------------------

`define CORE dut.u_core
`define IF   dut.u_core.u_if
`define CSRS dut.u_core.u_wb.u_csr_file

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
