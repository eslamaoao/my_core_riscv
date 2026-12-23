// -----------------------------------------------------------------------------
// File   : id_stage_sva.sv
// Owner  : Eslam Ashraf
// Brief  : Assertions of the ID stage: rules that must hold in every clock cycle
// Spec   : ID stage specification, sections 7.2, 8 and 9.2 (checklist: section 12)
// -----------------------------------------------------------------------------
// The rules are in a separate file, so the design files contain only hardware. The
// testbench attaches them to the design with one line, and the testbench of the
// complete core can do the same:
//
//   bind id_stage id_stage_sva u_sva (.*);
//
// Every rule has the same form:
//
//   if (this is true)  assert (this must be true too)  else broken("message");
//
// A broken rule stops the simulation in the cycle where it happens. The rules are
// ordinary clocked assertions and not "assert property", because free simulators
// ignore the second kind.
// -----------------------------------------------------------------------------

module id_stage_sva
  import core_pkg::*;
(
  // Ports of id_stage
  input logic       i_clk,
  input logic       i_rst_n,
  input if_id_t     i_if_id,
  input logic       i_ex_busy,
  input logic       i_flush,
  input logic       i_halt,
  input logic       i_id_ex_hold,
  input logic       i_id_ex_bubble,
  input logic       o_id_stall,
  input id_ex_t     o_id_ex,

  // Signals inside id_stage
  input logic       valid,
  input logic [4:0] rs1,
  input logic [4:0] rs2,
  input logic [4:0] rs3,
  input id_ex_t     id_ex_next
);

// The instruction in EX: what it does, and what kind it is
ctrl_t       ctrl;
logic [13:0] kind;

assign ctrl = o_id_ex.ctrl;
assign kind = {ctrl.branch, ctrl.jal, ctrl.jalr, ctrl.md_en, ctrl.fp_en, ctrl.mem_read, ctrl.mem_write,
               ctrl.amo_en, ctrl.csr_en, ctrl.fence, ctrl.fence_i, ctrl.ecall, ctrl.ebreak,
               ctrl.mret || ctrl.wfi};

// What happened in the last cycle
logic        was_hold;
logic        was_bubble;
logic        was_load_use;
id_ex_t      was_record;

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    was_hold     <= 1'b0;
    was_bubble   <= 1'b0;
    was_load_use <= 1'b0;
    was_record   <= ID_EX_BUBBLE;
   end
  else
   begin
    was_hold     <= i_id_ex_hold;
    was_bubble   <= i_id_ex_bubble;
    was_load_use <= o_id_stall && !i_ex_busy && !i_id_ex_hold;
    was_record   <= o_id_ex;
   end
 end

function automatic void broken (input string rule);
 $fatal(1, "id_stage rule broken: %s", rule);
endfunction

always @(posedge i_clk)
 begin
  if (i_rst_n)
   begin

    // -------------------------------------------------------------------------
    // The record that ID sends
    // -------------------------------------------------------------------------

    // The control part is never unknown (X)
    assert (!$isunknown({o_id_ex.valid, ctrl, o_id_ex.exc, o_id_stall})) else broken("a control signal is unknown");

    // An instruction that traps does nothing else (9.2)
    if (o_id_ex.exc.valid)  assert (ctrl == CTRL_NONE)              else broken("a trapping instruction does something");

    // A bubble does nothing and does not trap
    if (!o_id_ex.valid)     assert (ctrl == CTRL_NONE)              else broken("a bubble does something");
    if (!o_id_ex.valid)     assert (o_id_ex.exc == NO_EXCEPTION)    else broken("a bubble traps");

    // An instruction is only one thing at a time
    assert ($onehot0(kind))                                         else broken("an instruction is two things at once");

    // x0 is never written (7.2), and always reads as 0 (7.1)
    if (ctrl.reg_write)     assert (o_id_ex.rd != 5'd0)             else broken("x0 is written");
    if (valid && rs1 == 0)  assert (id_ex_next.rs1_data == 32'b0)   else broken("x0 does not read as 0 (rs1)");
    if (valid && rs2 == 0)  assert (id_ex_next.rs2_data == 32'b0)   else broken("x0 does not read as 0 (rs2)");
    if (valid && rs3 == 0)  assert (id_ex_next.rs3_data == 32'b0)   else broken("x0 does not read as 0 (rs3)");

    // EX never sees "dynamic" or a reserved rounding mode (9.1, check 4)
    assert (ctrl.fp_rm <= RM_RMM)                                   else broken("the rounding mode does not exist");

    // -------------------------------------------------------------------------
    // Stall, flush and bubble (8.3)
    // -------------------------------------------------------------------------

    // A flush beats a stall, and a bubble never stalls
    if (i_flush)            assert (!o_id_stall)                    else broken("a stall during a flush");
    if (!i_if_id.valid)     assert (!o_id_stall)                    else broken("a bubble stalls");

    // ID has nothing for EX while it is flushed, halted or stalled
    if (i_flush)            assert (!valid)                         else broken("ID sends an instruction during a flush");
    if (i_halt)             assert (!valid)                         else broken("ID sends an instruction during halt");
    if (o_id_stall)         assert (!valid)                         else broken("ID sends an instruction during a stall");

    // Load-use costs one cycle: after it, the load is in MEM (8.1)
    if (was_load_use)       assert (!o_id_stall)                    else broken("a load-use stall of two cycles");

    // -------------------------------------------------------------------------
    // The ID/EX register and the controller
    // -------------------------------------------------------------------------

    if (was_hold)           assert (o_id_ex === was_record)         else broken("ID/EX changed during a hold");
    if (was_bubble)         assert (!o_id_ex.valid)                 else broken("ID/EX did not load the bubble");

    // Rules for the controller: never both, and a bubble only when ID agrees
    if (i_id_ex_hold)       assert (!i_id_ex_bubble)                else broken("hold and bubble together");
    if (i_id_ex_bubble)     assert (!valid)                         else broken("a bubble replaces an instruction");
   end
 end

endmodule
