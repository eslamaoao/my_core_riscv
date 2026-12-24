// -----------------------------------------------------------------------------
// File   : lsu.sv
// Owner  : Eslam Ashraf
// Brief  : Load/store unit: runs every load, store and atomic instruction
// Spec   : MEM stage specification
// -----------------------------------------------------------------------------
// Memory answers one cycle after the request. So the unit works in two stages:
//
//   request side, while the instruction is in EX
//
//     address --> lsu_split --> allowed? --> lsu_request_fsm --> data port
//     rs2 ------> turn into the right byte lanes ------------>
//
//   answer side, while the instruction is in MEM
//
//     data port --> tracker --> lsu_load_align --> value for rd
//                      |
//                      +--> error: load or store access fault
//
// The tracker remembers what was asked, because the answer brings only data. At
// most one answer is open at any time.
//
// LR and SC: LR reserves an address. SC only writes if the reservation is still
// there. Every trap clears it, so an interrupt in between makes the SC fail.
// -----------------------------------------------------------------------------

module lsu
  import core_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // Request side: the instruction in EX
  input  lsu_req_t    i_req,
  output exc_t        o_exc,           // not allowed: nothing was sent
  output lsu_info_t   o_info,          // goes to MEM with the instruction

  // Answer side: the instruction in MEM
  input  lsu_info_t   i_mem_info,
  input  logic [31:0] i_mem_addr,      // its address
  output logic [31:0] o_load_data,     // value for rd
  output exc_t        o_mem_exc,       // the memory reported an error

  // Pipeline controller
  input  logic        i_ex_kill,       // an older instruction traps: send nothing
  input  logic        i_ex_flush,      // the instruction in EX is thrown away
  input  logic        i_clear_reservation,  // a trap is taken, or MRET
  output logic        o_req_stall,     // the instruction in EX must wait
  output logic        o_resp_stall,    // the instruction in MEM must wait
  output logic        o_seq_busy,      // in the middle of a sequence: no interrupt now

  // Protection
  input  priv_mode_e  i_priv_mode,
  input  logic        i_mprv,          // check as if in the mode in i_mpp
  input  priv_mode_e  i_mpp,
  input  pmp_t        i_pmp,

  // Data port
  output data_req_t   o_data_req,
  input  data_rsp_t   i_data_rsp
);

// What the open request was (MEM spec 4.5)
typedef struct packed
{
  logic        last;                   // it is the last one of the instruction
  logic        is_store;               // an error is a store fault
  logic        is_lr;
  logic        is_sc;
  logic        is_amo;
  logic        two_words;
  logic [31:0] addr;                   // for mtval, if it fails
  logic [3:0]  be_1;
  logic [1:0]  offset;
  logic [1:0]  size;
  logic        zero_extend;
} tracker_t;

logic        open;                     // a request waits for its answer
tracker_t    tracker;
logic [31:0] first_data;               // first word of two, or old value of an AMO

logic        answer_ok;
logic        answer_error;

// Reservation of LR
logic        reserved;
logic [29:0] reserved_word;

// Request side
priv_mode_e  check_mode;
logic        two_words;
logic [31:0] addr_1;
logic [31:0] addr_2;
logic [3:0]  be_1;
logic [3:0]  be_2;
logic [31:0] store_data;
logic        is_lr;
logic        is_sc;
logic        is_amo;                   // read and write in one instruction
logic        sc_blocked;               // no reservation: it must not write
logic        sc_fails;
logic        start;
logic        send_first;
logic        send_second;
logic        first_failed;
logic [31:0] old_value;
logic [31:0] amo_data;
logic        taken;                    // the memory takes a request in this cycle

assign answer_ok    = open && i_data_rsp.rvalid && !i_data_rsp.err;
assign answer_error = open && i_data_rsp.rvalid &&  i_data_rsp.err;

// =============================================================================
// Request side: the instruction is in EX
// =============================================================================

// -----------------------------------------------------------------------------
// 1. Which words, and is it allowed?
// -----------------------------------------------------------------------------

// With MPRV, machine mode can check its accesses as if it were user mode.
assign check_mode = (i_mprv && (i_priv_mode == PRIV_M)) ? i_mpp : i_priv_mode;

lsu_split u_split
(
  .i_req       (i_req),
  .i_priv_mode (check_mode),
  .i_pmp       (i_pmp),
  .o_two_words (two_words),
  .o_addr_1    (addr_1),
  .o_be_1      (be_1),
  .o_addr_2    (addr_2),
  .o_be_2      (be_2),
  .o_exc       (o_exc)
);

// -----------------------------------------------------------------------------
// 2. LR and SC
// -----------------------------------------------------------------------------

assign is_lr    = i_req.atomic && (i_req.amo_op == AMO_LR);
assign is_sc    = i_req.atomic && (i_req.amo_op == AMO_SC);
assign is_amo   = i_req.atomic && !is_lr && !is_sc;

// An SC directly behind its LR is in EX while the answer of the LR arrives.
always_comb
 begin
  if (tracker.is_lr && answer_ok)
   begin
    sc_blocked = is_sc && (tracker.addr[31:2] != addr_1[31:2]);
   end
  else
   begin
    sc_blocked = is_sc && !(reserved && (reserved_word == addr_1[31:2]));
   end
 end

assign sc_fails = i_req.valid && !o_exc.valid && sc_blocked;

// -----------------------------------------------------------------------------
// 3. Send the requests
// -----------------------------------------------------------------------------
// Start only when nothing older can go wrong any more: no older instruction traps,
// and its memory answer is here without an error.

assign start = i_req.valid && !o_exc.valid && !sc_blocked && !i_ex_kill && !i_ex_flush &&
               (!open || answer_ok);

lsu_request_fsm u_request_fsm
(
  .i_clk          (i_clk),
  .i_rst_n        (i_rst_n),
  .i_start        (start),
  .i_two_words    (two_words),
  .i_is_amo       (is_amo),
  .i_gnt          (i_data_rsp.gnt),
  .i_first_open   (open && !i_data_rsp.rvalid),
  .i_first_error  (answer_error),
  .o_send_first   (send_first),
  .o_send_second  (send_second),
  .o_first_failed (first_failed),
  .o_stall        (o_req_stall),
  .o_busy         (o_seq_busy)
);

// The same turned word is right for both halves: the byte enables choose.
always_comb
 begin
  unique case (i_req.addr[1:0])
   2'd0    : store_data =  i_req.wdata;
   2'd1    : store_data = {i_req.wdata[23:0], i_req.wdata[31:24]};
   2'd2    : store_data = {i_req.wdata[15:0], i_req.wdata[31:16]};
   default : store_data = {i_req.wdata[7:0],  i_req.wdata[31:8]};
  endcase
 end

// The write of an AMO goes out in the cycle in which the old value arrives, or
// later if the memory is busy.
assign old_value = open ? i_data_rsp.rdata : first_data;

lsu_amo_alu u_amo_alu
(
  .i_op  (i_req.amo_op),
  .i_old (old_value),
  .i_rs2 (i_req.wdata),
  .o_new (amo_data)
);

always_comb
 begin
  o_data_req.req     = send_first || send_second;
  o_data_req.lock    = is_amo;
  o_data_req.machine = (check_mode == PRIV_M);

  if (send_second && is_amo)
   begin
    o_data_req.addr  = addr_1;
    o_data_req.be    = 4'b1111;
    o_data_req.we    = 1'b1;
    o_data_req.wdata = amo_data;
   end
  else
   begin
    o_data_req.addr  = send_second ? addr_2 : addr_1;
    o_data_req.be    = send_second ? be_2   : be_1;
    o_data_req.we    = i_req.write && !is_amo;
    o_data_req.wdata = store_data;
   end
 end

assign taken = o_data_req.req && i_data_rsp.gnt;

// What MEM must know about the instruction
assign o_info.is_mem       = i_req.valid;
assign o_info.is_store     = i_req.write;
assign o_info.sc_failed    = sc_fails;
assign o_info.first_failed = first_failed;

// =============================================================================
// Answer side: the instruction is in MEM
// =============================================================================

// -----------------------------------------------------------------------------
// 4. Remember what was asked
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    open <= 1'b0;
   end
  else if (taken)
   begin
    open <= 1'b1;
   end
  else if (i_data_rsp.rvalid)
   begin
    open <= 1'b0;
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    tracker <= '0;
   end
  else if (taken)
   begin
    tracker.last        <= send_second || (!two_words && !is_amo);
    tracker.is_store    <= i_req.write;
    tracker.is_lr       <= is_lr;
    tracker.is_sc       <= is_sc;
    tracker.is_amo      <= is_amo;
    tracker.two_words   <= two_words;
    tracker.addr        <= (send_second && two_words) ? addr_2 : i_req.addr;
    tracker.be_1        <= be_1;
    tracker.offset      <= i_req.addr[1:0];
    tracker.size        <= i_req.size;
    tracker.zero_extend <= i_req.zero_extend;
   end
 end

always_ff @(posedge i_clk)
 begin
  if (answer_ok && !tracker.last)
   begin
    first_data <= i_data_rsp.rdata;
   end
 end

// -----------------------------------------------------------------------------
// 5. The value for rd
// -----------------------------------------------------------------------------

logic [31:0] aligned_data;

lsu_load_align u_load_align
(
  .i_two_words   (tracker.two_words),
  .i_first       (first_data),
  .i_be_1        (tracker.be_1),
  .i_rdata       (i_data_rsp.rdata),
  .i_offset      (tracker.offset),
  .i_size        (tracker.size),
  .i_zero_extend (tracker.zero_extend),
  .o_data        (aligned_data)
);

always_comb
 begin
  if (i_mem_info.sc_failed)
   begin
    o_load_data = 32'd1;               // SC: 1 = failed
   end
  else if (tracker.is_sc)
   begin
    o_load_data = 32'd0;               // SC: 0 = written
   end
  else if (tracker.is_amo)
   begin
    o_load_data = first_data;          // the value before the operation
   end
  else
   begin
    o_load_data = aligned_data;
   end
 end

// The instruction in MEM waits as long as its last answer is missing.
assign o_resp_stall = open && tracker.last && !i_data_rsp.rvalid;

// -----------------------------------------------------------------------------
// 6. Errors in the answer (MEM spec 4.7)
// -----------------------------------------------------------------------------

always_comb
 begin
  o_mem_exc = NO_EXCEPTION;

  if (i_mem_info.first_failed)
   begin
    o_mem_exc.valid = 1'b1;
    o_mem_exc.cause = i_mem_info.is_store ? EXC_STORE_ACCESS_FAULT : EXC_LOAD_ACCESS_FAULT;
    o_mem_exc.tval  = i_mem_addr;
   end
  else if (i_mem_info.is_mem && answer_error && tracker.last)
   begin
    o_mem_exc.valid = 1'b1;
    o_mem_exc.cause = tracker.is_store ? EXC_STORE_ACCESS_FAULT : EXC_LOAD_ACCESS_FAULT;
    o_mem_exc.tval  = tracker.addr;
   end
 end

// -----------------------------------------------------------------------------
// 7. The reservation
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    reserved      <= 1'b0;
    reserved_word <= '0;
   end
  else if (i_clear_reservation)
   begin
    reserved      <= 1'b0;
   end
  else if (is_sc && (taken || (sc_fails && !o_resp_stall && !i_ex_kill && !i_ex_flush)))
   begin
    reserved      <= 1'b0;             // every SC uses it up, also one that fails
   end
  else if (tracker.is_lr && answer_ok)
   begin
    reserved      <= 1'b1;
    reserved_word <= tracker.addr[31:2];
   end
 end

endmodule
