// -----------------------------------------------------------------------------
// File   : rv_rt_sva.sv
// Owner  : Eslam Ashraf
// Brief  : Assertions of the whole core: rules that must hold in every clock cycle
// Spec   : MEM spec 9.2, controller spec 9.2, IF spec 11
// -----------------------------------------------------------------------------
// The testbench attaches this file to the core with one line:
//
//   bind rv_rt_core rv_rt_sva u_sva (.*);
//
// A broken rule stops the simulation in the cycle where it happens. The rules are
// ordinary clocked assertions and not "assert property", because free simulators
// ignore the second kind.
// -----------------------------------------------------------------------------

module rv_rt_sva
  import core_pkg::*;
(
  input logic        i_clk,
  input logic        i_rst_n,

  // Data port
  input data_req_t   o_data_req,
  input data_rsp_t   i_data_rsp,

  // Signals inside rv_rt_core
  input if_id_t      if_id,
  input id_ex_t      id_ex,
  input ex_mem_t     ex_mem,
  input mem_wb_t     mem_wb,
  input logic        if_stall,
  input logic        id_stall,
  input logic        id_ex_hold,
  input logic        id_ex_bubble,
  input logic        ex_busy,
  input logic        ex_stall,
  input logic        ex_kill,
  input logic        ex_flush,
  input logic        ex_mem_hold,
  input logic        ex_mem_bubble,
  input logic        mem_wb_bubble,
  input logic        ex_redirect_valid,
  input logic        ex_fence_i,
  input logic        ex_pmp_write,
  input logic        redirect_valid,
  input logic        lsu_seq_busy,
  input logic        lsu_req_stall,
  input logic        lsu_resp_stall,
  input logic        rf_we,
  input logic [4:0]  rf_rd,
  input logic        trap_valid,
  input logic        mret_valid,
  input logic        wfi_valid,
  input logic        irq_accept,
  input logic        irq_commit,
  input csr_req_t    csr_req,
  input logic        fflags_we,
  input priv_mode_e  priv_mode,
  input priv_mode_e  mpp,
  input logic        mprv
);

function automatic void broken (input string rule);
 $fatal(1, "rv_rt_sva: broken rule: %s", rule);
endfunction

// -----------------------------------------------------------------------------
// What happened before
// -----------------------------------------------------------------------------

data_req_t   was_req;                  // a request that was not taken
logic        was_waiting;
logic        open;                     // a request waits for its answer
logic        killed_in_mem;            // the instruction there was blocked in EX
logic        killed_in_wb;
logic        irq_open;                 // accepted, not entered yet
logic        leaves_ex;
logic        taken;

assign taken     = o_data_req.req && i_data_rsp.gnt;
assign leaves_ex = id_ex.valid && !ex_busy && !ex_stall && !ex_flush && !ex_kill;

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    was_req       <= '0;
    was_waiting   <= 1'b0;
    open          <= 1'b0;
    killed_in_mem <= 1'b0;
    killed_in_wb  <= 1'b0;
    irq_open      <= 1'b0;
   end
  else
   begin
    was_req       <= o_data_req;
    was_waiting   <= o_data_req.req && !i_data_rsp.gnt;
    open          <= taken || (open && !i_data_rsp.rvalid);
    killed_in_wb  <= killed_in_mem && ex_mem.valid && !mem_wb_bubble;
    irq_open      <= irq_accept || (irq_open && !irq_commit && !trap_valid);

    if (!ex_mem_hold) killed_in_mem <= id_ex.valid && ex_kill && !ex_mem_bubble;
   end
 end

// -----------------------------------------------------------------------------
// The rules
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk)
 begin
  if (i_rst_n)
   begin
    // Nothing unknown on the signals that control the pipeline
    assert (!$isunknown({if_id.valid, id_ex.valid, ex_mem.valid, mem_wb.valid, if_stall, id_stall, ex_busy,
                         ex_stall, ex_kill, ex_flush, redirect_valid, rf_we, trap_valid, irq_accept}))
     else broken("a control signal is unknown");

    // --- Data port (MEM spec 9.2) ---
    if (was_waiting)
     assert (o_data_req == was_req) else broken("a request stays the same until it is taken");
    if (i_data_rsp.rvalid)
     assert (open) else broken("no answer without a request");
    if (taken && open)
     assert (i_data_rsp.rvalid) else broken("only one request is open");
    if (o_data_req.req)
     begin
      assert (o_data_req.addr[1:0] == 2'b00) else broken("the data port uses word addresses");
      assert (o_data_req.be inside {4'b0001, 4'b0010, 4'b0100, 4'b1000, 4'b0011, 4'b0110, 4'b1100,
                                    4'b0111, 4'b1110, 4'b1111})
       else broken("byte enables are neighbours and never empty");
      assert (id_ex.valid && !id_ex.exc.valid) else broken("only a real instruction sends a request");
      assert (id_ex.ctrl.amo_en || !o_data_req.lock) else broken("only atomics lock the bus");
      assert (o_data_req.machine == (((mprv && (priv_mode == PRIV_M)) ? mpp : priv_mode) == PRIV_M))
       else broken("the bus gets the mode in which the access was checked");
     end
    if (o_data_req.req && !lsu_seq_busy)
     assert (!ex_kill && !ex_flush) else broken("a cancelled instruction does not start a request");

    // --- Pipeline controller (controller spec 9.2) ---
    assert (!(id_ex_hold  && id_ex_bubble))  else broken("ID/EX: hold and bubble in one cycle");
    assert (!(ex_mem_hold && ex_mem_bubble)) else broken("EX/MEM: hold and bubble in one cycle");
    if (mem_wb.valid)
     assert (!killed_in_wb) else broken("an instruction that was blocked in EX never finishes");
    if (irq_accept)
     begin
      assert (!lsu_seq_busy) else broken("no interrupt in the middle of a memory sequence");
      assert (!irq_open)     else broken("one interrupt after the other");
     end
    if (irq_commit)
     begin
      assert (irq_open)      else broken("an interrupt is accepted before it is entered");
      assert (!ex_mem.valid) else broken("MEM is empty when an interrupt is entered");
     end
    assert (!(irq_commit && (trap_valid || mret_valid))) else broken("an interrupt never comes together with a trap");

    // --- EX: everything that leaves the stage happens in the last cycle (EX spec 5.3) ---
    if (ex_redirect_valid || ex_fence_i || ex_pmp_write || csr_req.we || fflags_we)
     assert (leaves_ex) else broken("EX changes something before the instruction leaves");

    // --- WB ---
    if (rf_we)
     assert (rf_rd != 5'd0) else broken("nobody writes x0");
    if (trap_valid)
     assert (!rf_we) else broken("an instruction that traps writes no register");
    assert ($countones({trap_valid, mret_valid, wfi_valid}) <= 1) else broken("trap, MRET and WFI exclude each other");
   end
 end

endmodule
