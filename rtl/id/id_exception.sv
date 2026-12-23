// -----------------------------------------------------------------------------
// File   : id_exception.sv
// Owner  : Eslam Ashraf
// Brief  : Decides whether the instruction in ID must trap, and why
// Spec   : ID stage specification, section 9
// -----------------------------------------------------------------------------
// Two things can be wrong with an instruction in ID:
//
//   1. The fetch failed. IF already knows it, and the instruction bits are
//      garbage, so nothing else matters.
//   2. The instruction is illegal. Seven checks decide it, numbered as in the
//      table of ID spec 9.1.
//
// This block does not start the trap. It only writes the reason into the record.
// The trap is taken when the instruction reaches WB, after all older
// instructions have finished.
//
// Timing: the checks read the instruction fields directly and work at the same
// time as the decoder. This is the longest path of ID, because the result also
// decides the stall.
// -----------------------------------------------------------------------------

module id_exception
  import core_pkg::*, id_pkg::*;
(
  // From IF/ID
  input  if_id_t      i_if_id,

  // From the decoder
  input  ctrl_t       i_ctrl,
  input  logic        i_uses_rm,       // the instruction has a rounding-mode field
  input  logic        i_unknown,       // no instruction has this encoding

  // From the CSR file
  input  priv_mode_e  i_priv_mode,
  input  logic [2:0]  i_frm,           // dynamic rounding mode
  input  logic        i_mstatus_tw,    // 1 = WFI is illegal in user mode
  input  logic [2:0]  i_mcounteren,    // counters that user mode may read

  output exc_t        o_exc
);

// Instruction fields
logic [2:0]  rm;                       // rounding mode
logic [11:0] csr_addr;

assign rm       = i_if_id.instr[14:12];
assign csr_addr = i_if_id.instr[31:20];

logic        user_mode;
logic        rm_reserved;              // the rounding mode does not exist
logic        csr_read_only;
logic        csr_needs_m;              // only machine mode may use this CSR
logic        counter_closed;           // mcounteren keeps user mode away from it

logic [7:1]  failed;                   // failed[n] = check n of ID spec 9.1 failed
logic        illegal;

// -----------------------------------------------------------------------------
// The seven checks (ID spec 9.1)
// -----------------------------------------------------------------------------

// Any mode that is not M counts as U, so a wrong value can never give more rights.
assign user_mode     = (i_priv_mode != PRIV_M);

// Codes 101 and 110 are reserved. Code 111 means "use frm", and frm itself must
// then hold a real mode.
assign rm_reserved   = (rm == 3'b101) || (rm == 3'b110) ||
                       ((rm == RM_DYN) && (i_frm > RM_RMM));

// The address of a CSR tells who may use it.
assign csr_read_only = (csr_addr[11:10] == 2'b11);
assign csr_needs_m   = (csr_addr[9:8]   != 2'b00);

always_comb
 begin
  unique case (csr_addr)
   CSR_CYCLE,   CSR_CYCLEH   : counter_closed = !i_mcounteren[MCOUNTEREN_CY];
   CSR_INSTRET, CSR_INSTRETH : counter_closed = !i_mcounteren[MCOUNTEREN_IR];
   default                   : counter_closed = 1'b0;
  endcase
 end

// 1. Unknown encoding. SRET, URET, SFENCE.VMA and DRET end here too, because the
//    decoder has no row for them.
assign failed[1] = i_unknown;

// 2. Reserved 16-bit encoding, found by the expander in IF
assign failed[2] = i_if_id.illegal_c;

// 3. Instruction longer than 32 bits
assign failed[3] = (i_if_id.instr[4:0] == 5'b11111);

// 4. Reserved rounding mode
assign failed[4] = i_uses_rm && rm_reserved;

// 5. The CSR does not exist, or the instruction writes a read-only CSR
assign failed[5] = i_ctrl.csr_en &&
                   (!csr_exists(csr_addr) || (i_ctrl.csr_we && csr_read_only));

// 6. User mode uses a machine-mode CSR, or a counter it may not read
assign failed[6] = i_ctrl.csr_en && user_mode && (csr_needs_m || counter_closed);

// 7. User mode runs MRET, or runs WFI while mstatus.TW = 1
assign failed[7] = user_mode && (i_ctrl.mret || (i_ctrl.wfi && i_mstatus_tw));

assign illegal   = |failed;

// -----------------------------------------------------------------------------
// The exception record (ID spec 9.2)
// -----------------------------------------------------------------------------

always_comb
 begin
  o_exc = NO_EXCEPTION;

  if (i_if_id.fetch_fault)
   begin
    o_exc.valid = 1'b1;
    o_exc.cause = EXC_INSTR_ACCESS_FAULT;
    o_exc.tval  = i_if_id.fault_addr;
    o_exc.vec   = i_if_id.fault_vec;
   end
  else if (illegal)
   begin
    o_exc.valid = 1'b1;
    o_exc.cause = EXC_ILLEGAL_INSTR;
    o_exc.tval  = i_if_id.is_compressed ? {16'b0, i_if_id.instr_orig[15:0]}
                                        : i_if_id.instr_orig;
   end
 end

endmodule
