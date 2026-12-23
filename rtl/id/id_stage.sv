// -----------------------------------------------------------------------------
// File   : id_stage.sv
// Owner  : Eslam Ashraf
// Brief  : ID (decode) stage, top level
// Spec   : ID stage specification, sections 2 and 3
// -----------------------------------------------------------------------------
// ID takes one instruction from IF/ID and gives EX one complete record: what to
// do (control signals), what to do it with (register values, immediate) and
// whether it must trap. All of this happens in one clock cycle.
//
//              +-------------+   +--------------+
//          +-->| id_decoder  |-->| id_exception |--------- ctrl, exc --+
//          |   +-------------+   +--------------+                      |
//          |          | immediate format                               |
//          |   +-------------+                                         |   +-------+
//  IF/ID --+-->| id_imm_gen  |---------------------------- imm --------+-->| ID/EX |--> EX
//          |   +-------------+                                         |   +-------+
//          |   +-------------+   +--------------+                      |
//          +-->| id_regfile  |-->| id_fwd_mux   |-- rs1, rs2, rs3 -----+
//          |   +-------------+   | (three)      |                      |
//          |                     +--------------+                      |
//          |                            ^ results of EX, MEM and WB    |
//          |   +----------------+                                      |
//          +-->| id_hazard_unit |------------------------- valid ------+
//              +----------------+
//                      |
//                      +--> id_stall, to the pipeline controller
//
// Only the register file and the ID/EX register store something. Everything else
// is combinational.
// -----------------------------------------------------------------------------

module id_stage
  import core_pkg::*, id_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,         // active low, released synchronously

  // From IF: the IF/ID register
  input  if_id_t      i_if_id,

  // From EX
  input  logic [31:0] i_ex_result,     // result of the instruction in EX
  input  logic        i_ex_busy,       // divider or FPU still working

  // From MEM
  input  logic        i_mem_reg_write, // the instruction in MEM writes rd
  input  logic [4:0]  i_mem_rd,
  input  logic [31:0] i_mem_result,    // its result, or the load data

  // From WB
  input  logic        i_wb_we,         // register file write
  input  logic [4:0]  i_wb_rd,
  input  logic [31:0] i_wb_data,

  // From the pipeline controller
  input  logic        i_flush,         // throw away the instruction in ID
  input  logic        i_halt,          // a status CSR instruction is still running
  input  logic        i_id_ex_hold,    // ID/EX keeps its instruction
  input  logic        i_id_ex_bubble,  // ID/EX loads a bubble

  // From the CSR file
  input  priv_mode_e  i_priv_mode,     // current privilege mode
  input  logic [2:0]  i_frm,           // dynamic rounding mode
  input  logic        i_mstatus_tw,    // 1 = WFI is illegal in user mode
  input  logic [2:0]  i_mcounteren,    // counters that user mode may read

  // To the pipeline controller
  output logic        o_id_stall,      // hold the PC and IF/ID

  // To EX: the ID/EX register
  output id_ex_t      o_id_ex
);

// Source registers. They are in the same place in every instruction format.
logic [4:0]  rs1;
logic [4:0]  rs2;
logic [4:0]  rs3;

// Decoder outputs
ctrl_t       dec_ctrl;
imm_sel_e    imm_sel;
logic        dec_uses_rs1;
logic        dec_uses_rs2;
logic        dec_uses_rs3;
logic        uses_rm;
logic        unknown;

// The same, after the exception check
exc_t        exc;
ctrl_t       ctrl;
logic        uses_rs1;
logic        uses_rs2;
logic        uses_rs3;

// Operands
logic [31:0] imm;
logic [31:0] rf_rs1;                   // from the register file
logic [31:0] rf_rs2;
logic [31:0] rf_rs3;
fwd_src_t    fwd_ex;                   // results of the older instructions
fwd_src_t    fwd_mem;
fwd_src_t    fwd_wb;
logic [31:0] rs1_data;                 // final values
logic [31:0] rs2_data;
logic [31:0] rs3_data;

// ID/EX
logic        ex_is_load;               // the instruction in EX gets its result in MEM
logic        valid;                    // ID has a real instruction for EX
logic        send;                     // the controller lets it go
id_ex_t      id_ex_next;               // record built in this cycle
id_ex_t      id_ex;                    // ID/EX register: the instruction in EX

assign rs1 = i_if_id.instr[19:15];
assign rs2 = i_if_id.instr[24:20];
assign rs3 = i_if_id.instr[31:27];

// -----------------------------------------------------------------------------
// 1. Decode the instruction
// -----------------------------------------------------------------------------

id_decoder u_decoder
(
  .i_instr    (i_if_id.instr),
  .i_frm      (i_frm),
  .o_ctrl     (dec_ctrl),
  .o_imm_sel  (imm_sel),
  .o_uses_rs1 (dec_uses_rs1),
  .o_uses_rs2 (dec_uses_rs2),
  .o_uses_rs3 (dec_uses_rs3),
  .o_uses_rm  (uses_rm),
  .o_unknown  (unknown)
);

// -----------------------------------------------------------------------------
// 2. Must it trap?
// -----------------------------------------------------------------------------

id_exception u_exception
(
  .i_if_id      (i_if_id),
  .i_ctrl       (dec_ctrl),
  .i_uses_rm    (uses_rm),
  .i_unknown    (unknown),
  .i_priv_mode  (i_priv_mode),
  .i_frm        (i_frm),
  .i_mstatus_tw (i_mstatus_tw),
  .i_mcounteren (i_mcounteren),
  .o_exc        (exc)
);

// An instruction that traps does nothing else, and reads no registers, so it
// never waits for a load (ID spec 9.2).
assign ctrl     = exc.valid ? CTRL_NONE : dec_ctrl;
assign uses_rs1 = dec_uses_rs1 && !exc.valid;
assign uses_rs2 = dec_uses_rs2 && !exc.valid;
assign uses_rs3 = dec_uses_rs3 && !exc.valid;

// -----------------------------------------------------------------------------
// 3. Build the immediate
// -----------------------------------------------------------------------------

id_imm_gen u_imm_gen
(
  .i_instr   (i_if_id.instr[31:7]),
  .i_imm_sel (imm_sel),
  .o_imm     (imm)
);

// -----------------------------------------------------------------------------
// 4. Read the registers
// -----------------------------------------------------------------------------

id_regfile u_regfile
(
  .i_clk     (i_clk),
  .i_we      (i_wb_we),
  .i_waddr   (i_wb_rd),
  .i_wdata   (i_wb_data),
  .i_raddr_a (rs1),
  .i_raddr_b (rs2),
  .i_raddr_c (rs3),
  .o_rdata_a (rf_rs1),
  .o_rdata_b (rf_rs2),
  .o_rdata_c (rf_rs3)
);

// -----------------------------------------------------------------------------
// 5. Replace old register values with newer results
// -----------------------------------------------------------------------------
// A load in EX has no data yet, so it cannot forward. The hazard unit makes ID
// wait one cycle, and the data then comes from MEM.

assign ex_is_load = id_ex.ctrl.mem_read || id_ex.ctrl.amo_en;

assign fwd_ex.we    = id_ex.valid && id_ex.ctrl.reg_write && !ex_is_load;
assign fwd_ex.rd    = id_ex.rd;
assign fwd_ex.data  = i_ex_result;

assign fwd_mem.we   = i_mem_reg_write;
assign fwd_mem.rd   = i_mem_rd;
assign fwd_mem.data = i_mem_result;

assign fwd_wb.we    = i_wb_we;
assign fwd_wb.rd    = i_wb_rd;
assign fwd_wb.data  = i_wb_data;

id_fwd_mux u_fwd_rs1
(
  .i_uses_rs (uses_rs1),
  .i_rs      (rs1),
  .i_rf_data (rf_rs1),
  .i_ex      (fwd_ex),
  .i_mem     (fwd_mem),
  .i_wb      (fwd_wb),
  .o_data    (rs1_data)
);

id_fwd_mux u_fwd_rs2
(
  .i_uses_rs (uses_rs2),
  .i_rs      (rs2),
  .i_rf_data (rf_rs2),
  .i_ex      (fwd_ex),
  .i_mem     (fwd_mem),
  .i_wb      (fwd_wb),
  .o_data    (rs2_data)
);

id_fwd_mux u_fwd_rs3
(
  .i_uses_rs (uses_rs3),
  .i_rs      (rs3),
  .i_rf_data (rf_rs3),
  .i_ex      (fwd_ex),
  .i_mem     (fwd_mem),
  .i_wb      (fwd_wb),
  .o_data    (rs3_data)
);

// -----------------------------------------------------------------------------
// 6. Can it leave ID now?
// -----------------------------------------------------------------------------

id_hazard_unit u_hazard_unit
(
  .i_if_valid     (i_if_id.valid),
  .i_uses_rs1     (uses_rs1),
  .i_uses_rs2     (uses_rs2),
  .i_uses_rs3     (uses_rs3),
  .i_rs1          (rs1),
  .i_rs2          (rs2),
  .i_rs3          (rs3),
  .i_ex_valid     (id_ex.valid),
  .i_ex_is_load   (ex_is_load),
  .i_ex_reg_write (id_ex.ctrl.reg_write),
  .i_ex_rd        (id_ex.rd),
  .i_ex_busy      (i_ex_busy),
  .i_flush        (i_flush),
  .i_halt         (i_halt),
  .o_id_stall     (o_id_stall),
  .o_valid        (valid)
);

// -----------------------------------------------------------------------------
// 7. Build the record for EX
// -----------------------------------------------------------------------------
// A bubble has valid, ctrl and exc all 0, so it can never do anything in a later
// stage. Its data fields do not matter. They are not cleared, because then every
// data bit would have to wait for the stall signal.

assign send = valid && !i_id_ex_bubble;

always_comb
 begin
  // Data
  id_ex_next.pc       = i_if_id.pc;
  id_ex_next.pc_link  = i_if_id.pc + (i_if_id.is_compressed ? 32'd2 : 32'd4);
  id_ex_next.rs1_data = rs1_data;
  id_ex_next.rs2_data = rs2_data;
  id_ex_next.rs3_data = rs3_data;
  id_ex_next.imm      = exc.valid ? 32'b0 : imm;       // a trap has no immediate
  id_ex_next.rd       = i_if_id.instr[11:7];
  id_ex_next.funct3   = i_if_id.instr[14:12];

  // What to do with it
  id_ex_next.valid    = send;
  id_ex_next.ctrl     = send ? ctrl : CTRL_NONE;
  id_ex_next.exc      = send ? exc  : NO_EXCEPTION;
 end

// -----------------------------------------------------------------------------
// 8. ID/EX register
// -----------------------------------------------------------------------------
// The controller drives it, like every other pipeline register (controller spec,
// section 4.2). While EX is busy it holds: anything else would erase the
// instruction that EX is still working on.

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    id_ex <= ID_EX_BUBBLE;
   end
  else if (!i_id_ex_hold)
   begin
    id_ex <= id_ex_next;
   end
 end

assign o_id_ex = id_ex;

endmodule
