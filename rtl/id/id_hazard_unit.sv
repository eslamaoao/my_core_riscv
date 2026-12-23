// -----------------------------------------------------------------------------
// File   : id_hazard_unit.sv
// Owner  : Eslam Ashraf
// Brief  : Hazard unit: can the instruction leave ID in this cycle?
// Spec   : ID stage specification, section 8
// -----------------------------------------------------------------------------
// Forwarding solves almost every data dependency. One case is left: a load in EX
// has no data yet, so an instruction that needs it must wait one cycle.
//
//   lw  x5, 0(x1)       in EX : the data arrives in MEM, one cycle later
//   add x6, x5, x2      in ID : waits 1 cycle, then takes x5 from MEM
//
// Priority (ID spec 8.3): a flush beats a stall, and a bubble never stalls.
// -----------------------------------------------------------------------------

module id_hazard_unit
(
  // Instruction in ID
  input  logic       i_if_valid,       // it is a real instruction
  input  logic       i_uses_rs1,
  input  logic       i_uses_rs2,
  input  logic       i_uses_rs3,
  input  logic [4:0] i_rs1,
  input  logic [4:0] i_rs2,
  input  logic [4:0] i_rs3,

  // Instruction in EX
  input  logic       i_ex_valid,
  input  logic       i_ex_is_load,     // load, LR, SC or AMO
  input  logic       i_ex_reg_write,   // already 0 when its rd is x0
  input  logic [4:0] i_ex_rd,
  input  logic       i_ex_busy,        // divider or FPU still working

  // From the pipeline controller
  input  logic       i_flush,          // throw away the instruction in ID
  input  logic       i_halt,           // wait for a status CSR instruction

  output logic       o_id_stall,       // to the controller: hold the PC and IF/ID
  output logic       o_valid           // 1 = the instruction goes to EX, 0 = bubble
);

logic needs_ex_rd;                     // a source register is the rd of EX
logic load_use;

assign needs_ex_rd = (i_uses_rs1 && (i_rs1 == i_ex_rd)) ||
                     (i_uses_rs2 && (i_rs2 == i_ex_rd)) ||
                     (i_uses_rs3 && (i_rs3 == i_ex_rd));

assign load_use    = i_ex_valid && i_ex_is_load && i_ex_reg_write && needs_ex_rd;

assign o_id_stall  = i_if_valid && !i_flush && (load_use || i_ex_busy);

assign o_valid     = i_if_valid && !i_flush && !i_halt && !o_id_stall;

endmodule
