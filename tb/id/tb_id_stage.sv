// -----------------------------------------------------------------------------
// File   : tb_id_stage.sv
// Owner  : Eslam Ashraf
// Brief  : Test of the complete ID stage inside a small model of the core
// Spec   : ID stage specification, sections 7, 8 and 12
//          Pipeline controller specification, sections 4 to 6
// -----------------------------------------------------------------------------
// The DUT sits between simple models of IF, EX, MEM, WB, the CSR file and the
// pipeline controller:
//
//   program --> IF/ID --> [ DUT: ID and ID/EX ] --> EX --> MEM --> WB
//                              ^   forwarding, stall, flush        |
//                              +-----------------------------------+
//
// The models do not calculate anything. The result of an instruction is a random
// number, because ID only has to bring that number to the instructions that need
// it. Where the real core has no valid value yet, the models drive X, so a value
// that is taken too early is always seen.
//
// In every clock cycle the test compares with the model:
//   - o_id_stall
//   - the complete ID/EX record, also during bubbles, holds and flushes
//
// Part 1: directed tests, one per line of the checklist in ID spec 12.
// Part 2: random programs with random stalls, traps and interrupts.
//
// To run it: tb/id/run.do. Options of one simulation: +cycles=200000 for the
// length of part 2, and -sv_seed 7 for other random programs.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_id_stage;

import core_pkg::*;
import id_ref_pkg::*;
import riscv_opcodes_pkg::*;

// =============================================================================
// 1. Clock, reset and DUT
// =============================================================================

logic        clk   = 1'b0;
logic        rst_n = 1'b0;

always #5 clk = ~clk;                  // 100 MHz

if_id_t      if_id;
logic [31:0] ex_result;
logic        ex_busy;
logic        mem_reg_write;
logic [31:0] mem_result;
logic        wb_we;
logic        id_flush;
logic        halt;
logic        id_ex_hold;
logic        id_ex_bubble;
csr_state_t  csr;                      // what the CSR file holds now
logic        id_stall;
id_ex_t      id_ex;

// One instruction on its way through the model
typedef struct
{
  id_ex_t      rec;                    // the record that ID must send for it
  logic [2:0]  reads;                  // operands it reads: {rs3, rs2, rs1}
  logic [31:0] result;                 // the value it writes to rd
  int          ex_wait;                // extra cycles in EX (divide, float)
  int          req_wait;               // extra cycles until the LSU takes the request
  int          mem_wait;               // extra cycles until the load data arrives
} slot_t;

localparam slot_t BUBBLE = '{rec: ID_EX_BUBBLE, reads: 3'b000, result: 32'b0,
                             ex_wait: 0, req_wait: 0, mem_wait: 0};

slot_t       ex;                       // the instruction in EX, MEM and WB
slot_t       mem;
slot_t       wb;

id_stage u_dut
(
  .i_clk           (clk),
  .i_rst_n         (rst_n),
  .i_if_id         (if_id),
  .i_ex_result     (ex_result),
  .i_ex_busy       (ex_busy),
  .i_mem_reg_write (mem_reg_write),
  .i_mem_rd        (mem.rec.rd),
  .i_mem_result    (mem_result),
  .i_wb_we         (wb_we),
  .i_wb_rd         (wb.rec.rd),
  .i_wb_data       (wb.result),
  .i_flush         (id_flush),
  .i_halt          (halt),
  .i_id_ex_hold    (id_ex_hold),
  .i_id_ex_bubble  (id_ex_bubble),
  .i_priv_mode     (csr.user_mode ? PRIV_U : PRIV_M),
  .i_frm           (csr.frm),
  .i_mstatus_tw    (csr.tw),
  .i_mcounteren    (csr.mcounteren),
  .o_id_stall      (id_stall),
  .o_id_ex         (id_ex)
);

bind id_stage id_stage_sva u_sva (.*);  // the assertions, see id_stage_sva.sv

// =============================================================================
// 2. Model of EX, MEM, WB and the controller
// =============================================================================

typedef enum {RUN, DRAIN, REDIRECT} state_e;

state_e      state;
logic        irq;                      // an interrupt wants to be taken

logic        req_stall;                // the names below are those of the
logic        resp_stall;               // controller specification
logic        hold_ex;
logic        ex_kill;
logic        irq_accept;
logic        commit_flush;
logic        ex_redirect;
logic        ex_flush;

function automatic logic is_load (input slot_t s);
 return s.rec.ctrl.mem_read || s.rec.ctrl.amo_en;
endfunction

// The instruction ends the program flow when it reaches WB
function automatic logic stops (input slot_t s);
 return s.rec.exc.valid   || s.rec.ctrl.ecall || s.rec.ctrl.ebreak ||
        s.rec.ctrl.mret   || s.rec.ctrl.wfi;
endfunction

assign ex_busy       = (ex.ex_wait   > 0);
assign req_stall     = (ex.req_wait  > 0);
assign resp_stall    = (mem.mem_wait > 0);

assign ex_result     = (is_load(ex) || ex_busy) ? 'x : ex.result;
assign mem_result    = resp_stall ? 'x : mem.result;
assign mem_reg_write = mem.rec.ctrl.reg_write;
assign wb_we         = wb.rec.ctrl.reg_write;

// Controller specification, sections 4.2, 4.3, 5.2 and 6.1
assign halt          = id_ex.ctrl.csr_status || mem.rec.ctrl.csr_status || wb.rec.ctrl.csr_status;
assign hold_ex       = resp_stall || req_stall || ex_busy;
assign ex_kill       = stops(mem) || stops(wb);
assign commit_flush  = stops(wb);
assign irq_accept    = irq && (state == RUN) && !ex_kill;
assign ex_flush      = commit_flush || irq_accept;
assign ex_redirect   = (ex.rec.ctrl.jal || ex.rec.ctrl.jalr || ex.rec.ctrl.fence_i ||
                       (ex.rec.ctrl.branch && ex.result[0])) && !hold_ex && !ex_kill;
assign id_flush      = (state != RUN) || commit_flush || irq_accept || ex_redirect;
assign id_ex_hold    = hold_ex && !id_flush;
assign id_ex_bubble  = id_flush || (!hold_ex && (id_stall || halt));

// =============================================================================
// 3. The program: directed or random
// =============================================================================

if_id_t      program_q [$];            // instructions that IF still has to send
bit          random_mode = 0;

localparam int EX_CYCLES  = 6;         // directed tests: extra cycles of a divide
localparam int MEM_CYCLES = 3;         // directed tests: extra cycles of a late load
bit          late_data = 0;            // directed tests: load data arrives late

function automatic if_id_t fetched (input logic [31:0] instr);
 if_id_t d    = '0;
 d.valid      = 1'b1;
 d.pc         = $urandom & ~32'h1;
 d.instr      = instr;
 d.instr_orig = instr;
 return d;
endfunction

// ECALL, EBREAK, MRET and WFI empty the pipeline, so they must not come too often
function automatic logic row_stops (input int row);
 return row_ctrl[row].ecall || row_ctrl[row].ebreak || row_ctrl[row].mret || row_ctrl[row].wfi;
endfunction

// A legal instruction in most cases. Few registers, so many dependencies.
function automatic if_id_t random_instruction ();
 static int csrs [] = '{'h001, 'h002, 'h003, 'h300, 'h306, 'h340, 'h341, 'h343, 'h345, 'hB00, 'hC00, 'hC02, 'hF14, 'h7C0};
 if_id_t      d;
 logic [31:0] instr;
 int          row;

 do row = $urandom_range(0, NUM_INSTR - 1);
 while (row_stops(row) && $urandom_range(0, 3) != 0);

 instr = $urandom;
 if ($urandom_range(0, 7) != 0)
  begin
   instr[11:7]  = $urandom_range(0, 5);
   instr[19:15] = $urandom_range(0, 5);
   instr[24:20] = $urandom_range(0, 5);
   instr[31:27] = $urandom_range(0, 5);
  end
 instr = instr_of_row(row, instr);
 if (row_ctrl[row].csr_en)
   instr[31:20] = csrs[$urandom_range(0, csrs.size() - 1)];
 if ($urandom_range(0, 63) == 0)
   instr = $urandom;                                             // often illegal

 d               = fetched(instr);
 d.is_compressed = ($urandom_range(0, 3) == 0);
 if (d.is_compressed)
  begin
   d.instr_orig  = $urandom & 32'h0000FFFF;
   d.illegal_c   = ($urandom_range(0, 31) == 0);
  end
 d.fetch_fault   = ($urandom_range(0, 63) == 0);
 d.fault_addr    = $urandom;
 d.fault_cause   = $urandom;
 d.fault_vec     = $urandom;
 return d;
endfunction

// What IF puts into IF/ID next. A bubble carries garbage on purpose.
function automatic if_id_t next_from_if ();
 if_id_t d;
 if (random_mode && $urandom_range(0, 7) != 0) return random_instruction();
 if (program_q.size() > 0)                     return program_q.pop_front();
 d       = random_instruction();
 d.valid = 1'b0;
 return d;
endfunction

// =============================================================================
// 4. The expected record: a simple in-order machine
// =============================================================================
// An instruction is "executed" completely at the moment it leaves ID, so the
// next one always finds the right register values here, whatever the pipeline
// does. ID must deliver the same values with its forwarding muxes and stalls.

logic [31:0] arch_regs [32];           // registers after the last instruction that left ID
csr_state_t  arch_csr;                 // CSR values after it
logic [31:0] committed [32];           // registers after the last instruction that left WB

// The CSR fields that ID uses, after a CSR instruction
function automatic csr_state_t csr_after (input csr_state_t old, input id_ex_t rec);
 csr_state_t  c     = old;
 logic [31:0] value = rec.ctrl.csr_imm ? rec.imm : rec.rs1_data;
 logic [31:0] reg_value;

 if (!rec.ctrl.csr_we) return c;

 case (rec.ctrl.csr_addr)
  12'h300 : reg_value = 32'(old.tw) << 21;                       // mstatus.TW
  12'h306 : reg_value = 32'(old.mcounteren);
  12'h002 : reg_value = 32'(old.frm);
  12'h003 : reg_value = 32'(old.frm) << 5;                       // fcsr[7:5] = frm
  default : return c;
 endcase

 case (rec.ctrl.csr_op)
  CSR_OP_WRITE : reg_value = value;
  CSR_OP_SET   : reg_value = reg_value |  value;
  default      : reg_value = reg_value & ~value;
 endcase

 case (rec.ctrl.csr_addr)
  12'h300 : c.tw         = reg_value[21];
  12'h306 : c.mcounteren = reg_value[2:0];
  12'h002 : c.frm        = reg_value[2:0];
  default : c.frm        = reg_value[7:5];
 endcase
 return c;
endfunction

// Executes the instruction in ID and returns what ID must send to EX
task automatic execute (input answer_t a, output slot_t s);
 s              = BUBBLE;
 s.rec.valid    = 1'b1;
 s.rec.pc       = if_id.pc;
 s.rec.pc_link  = if_id.pc + (if_id.is_compressed ? 2 : 4);
 s.rec.rs1_data = arch_regs[if_id.instr[19:15]];
 s.rec.rs2_data = arch_regs[if_id.instr[24:20]];
 s.rec.rs3_data = arch_regs[if_id.instr[31:27]];
 s.rec.imm      = a.imm;
 s.rec.rd       = if_id.instr[11:7];
 s.rec.funct3   = if_id.instr[14:12];
 s.rec.ctrl     = a.ctrl;
 s.rec.exc      = a.exc;
 s.reads        = {a.rs3, a.rs2, a.rs1};

 // LUI gives its real value, so a directed test can put a known number in a register
 s.result       = (a.ctrl.alu_op == ALU_PASS_B && !a.ctrl.csr_en) ? a.imm : $urandom;

 if (a.ctrl.md_en || a.ctrl.fp_en)
   s.ex_wait  = !random_mode ? (a.ctrl.md_en && a.ctrl.md_op >= MD_DIV ? EX_CYCLES : 0) : some_cycles();
 if (a.ctrl.mem_read || a.ctrl.mem_write || a.ctrl.amo_en)
  begin
   s.req_wait = !random_mode ? 0 : some_cycles();
   s.mem_wait = !random_mode ? (late_data ? MEM_CYCLES : 0) : some_cycles();
  end

 if (a.ctrl.reg_write) arch_regs[s.rec.rd] = s.result;
 arch_csr = csr_after(arch_csr, s.rec);
endtask

function automatic int some_cycles ();
 return ($urandom_range(0, 2) != 0) ? 0 : $urandom_range(1, 4);
endfunction

// =============================================================================
// 5. Compare, then move everything one cycle forward
// =============================================================================

longint unsigned cycle   = 0;
int              errors  = 0;
int              held    = 0;          // ID/EX kept its instruction at the last clock edge
int              entered [$];          // cycle in which each instruction entered EX
id_ex_t          last;                 // the last instruction that entered EX
int              hits [string] = '{default: 0};   // how often each interesting case happened

function automatic void fail (input string what);
 errors++;
 if (errors <= 10) $display("ERROR  cycle %0d: %s", cycle, what);
endfunction

function automatic void compare (input answer_t a);
 id_ex_t  got = id_ex;
 logic    load_use;
 logic    want_stall;

 // The register. In a bubble only valid, ctrl and exc matter (they must be 0).
 // In an instruction, operands that it does not read do not matter.
 if (!ex.rec.valid)
  begin
   got       = ID_EX_BUBBLE;
   got.valid = id_ex.valid;
   got.ctrl  = id_ex.ctrl;
   got.exc   = id_ex.exc;
  end
 else
  begin
   if (!ex.reads[0]) got.rs1_data = ex.rec.rs1_data;
   if (!ex.reads[1]) got.rs2_data = ex.rec.rs2_data;
   if (!ex.reads[2]) got.rs3_data = ex.rec.rs3_data;
  end
 if (got !== ex.rec)
   fail($sformatf("ID/EX is wrong\n         got  %p\n         want %p", got, ex.rec));

 // The stall
 load_use   = is_load(ex) && ex.rec.ctrl.reg_write &&
              ((a.rs1 && if_id.instr[19:15] == ex.rec.rd) ||
               (a.rs2 && if_id.instr[24:20] == ex.rec.rd) ||
               (a.rs3 && if_id.instr[31:27] == ex.rec.rd));
 want_stall = if_id.valid && !id_flush && (load_use || ex_busy);
 if (id_stall !== want_stall)
   fail($sformatf("id_stall is %b, must be %b, instruction %h", id_stall, want_stall, if_id.instr));

 // Which interesting cases happened
 if (load_use && want_stall)            hits["load-use stall"]++;
 if (load_use && if_id.valid && id_flush) hits["flush during a load-use stall"]++;
 if (ex_busy  && id_flush)              hits["flush while EX is busy"]++;
 if (halt     && id_flush)              hits["flush during halt"]++;
 if (halt     && if_id.valid)           hits["halt"]++;
 if (id_ex_hold)                        hits["ID/EX holds"]++;
 if (irq_accept)                        hits["interrupt"]++;
 if (commit_flush)                      hits["trap, MRET or WFI"]++;
 if (ex_redirect)                       hits["taken branch or jump"]++;
endfunction

// Where the newest value of a register is, for the summary
function automatic void count_source (input string operand, input logic [4:0] r);
 string from = "register file";
 if      (r == 0)                                from = "x0";
 else if (ex.rec.ctrl.reg_write  && ex.rec.rd  == r) from = "EX";
 else if (mem.rec.ctrl.reg_write && mem.rec.rd == r) from = is_load(mem) ? "MEM (load)" : "MEM";
 else if (wb.rec.ctrl.reg_write  && wb.rec.rd  == r) from = "WB";
 hits[{operand, " from ", from}]++;
endfunction

task automatic advance (input answer_t a);
 slot_t next_ex  = ex;
 slot_t next_mem = mem;
 slot_t next_wb;

 if (wb_we) committed[wb.rec.rd] = wb.result;

 // MEM/WB never holds
 next_wb = (commit_flush || resp_stall) ? BUBBLE : mem;

 // EX/MEM
 if      (commit_flush) next_mem = BUBBLE;
 else if (resp_stall)   next_mem.mem_wait--;
 else                   next_mem = (hold_ex || ex_flush) ? BUBBLE : ex;

 // A CSR is written when its instruction leaves EX
 if (!hold_ex && !ex_flush && !ex_kill) csr <= csr_after(csr, ex.rec);

 // ID/EX
 if (id_ex_bubble)
  begin
   next_ex = BUBBLE;
  end
 else if (id_ex_hold)
  begin
   if (ex_busy)                  next_ex.ex_wait--;
   if (req_stall && !resp_stall) next_ex.req_wait--;
  end
 else if (if_id.valid)
  begin
   // Older instructions must have finished with the CSRs that ID uses (8.5)
   if (csr != arch_csr) fail("an instruction left ID before a status CSR was written");
   if (a.rs1) count_source("rs1", if_id.instr[19:15]);
   if (a.rs2) count_source("rs2", if_id.instr[24:20]);
   if (a.rs3) count_source("rs3", if_id.instr[31:27]);
   execute(a, next_ex);
  end
 else
  begin
   next_ex = BUBBLE;
  end

 // IF/ID
 if      (id_flush)                         if_id <= '{valid: 1'b0, default: '1};
 else if (!hold_ex && !id_stall && !halt)   if_id <= next_from_if();

 // A trap or interrupt throws away instructions that this model has already
 // executed: go back to the registers of the instructions that are left.
 if (ex_flush)
  begin
   arch_regs = committed;
   if (next_wb.rec.ctrl.reg_write)  arch_regs[next_wb.rec.rd]  = next_wb.result;
   if (next_mem.rec.ctrl.reg_write) arch_regs[next_mem.rec.rd] = next_mem.result;
   arch_csr  = csr;
  end
 if (commit_flush && random_mode)      arch_csr.user_mode = $urandom;
 else if (commit_flush)                arch_csr.user_mode = wb.rec.ctrl.mret ? 1'b1 : wb.rec.exc.valid ? 1'b0 : csr.user_mode;
 if (commit_flush)                     csr <= arch_csr;

 // The controller state
 case (state)
  RUN     : if (commit_flush) state <= REDIRECT; else if (irq_accept) state <= DRAIN;
  DRAIN   : if (commit_flush || !next_mem.rec.valid) state <= REDIRECT;
  default : state <= RUN;
 endcase

 irq  <= random_mode && ($urandom_range(0, 99) == 0);
 ex   <= next_ex;
 mem  <= next_mem;
 wb   <= next_wb;
 held  = id_ex_hold;
endtask

always @(posedge clk)
 begin
  automatic answer_t answer;           // what the reference model says about ID now

  cycle++;
  if (rst_n)
   begin
    answer = ref_answer(if_id, csr);
    compare(answer);
    if (id_ex.valid && !held)
     begin
      entered.push_back(cycle);
      last = id_ex;
     end
    advance(answer);
   end
 end

// =============================================================================
// 6. Directed tests
// =============================================================================

localparam logic [31:0] NOP = 32'h0000_0013;                     // addi x0, x0, 0

int directed = 0;

// Runs a short program. gaps[i] is the number of cycles between instruction i and
// instruction i+1 entering EX: 1 = no wait, 2 = one stall, and so on.
task automatic run (input string name, input logic [31:0] instr [], input int gaps [$]);
 int gap;
 int want;

 entered.delete();
 foreach (instr[i]) program_q.push_back(fetched(instr[i]));
 repeat (instr.size() + 25) @(posedge clk);
 #1;

 directed++;
 if (entered.size() != gaps.size() + 1)
  begin
   fail($sformatf("%s: %0d instructions entered EX, must be %0d", name, entered.size(), gaps.size() + 1));
   return;
  end
 foreach (gaps[i])
  begin
   gap  = entered[i+1] - entered[i];
   want = gaps[i];
   if (gap != want)
     fail($sformatf("%s: instruction %0d came after %0d cycles, must be %0d", name, i + 1, gap, want));
  end
endtask

task automatic expect_true (input string name, input logic ok);
 if (ok !== 1'b1) fail(name);
endtask

// Only between two programs, when the pipeline is empty
task automatic set_csr (input logic user_mode, input logic tw, input logic [2:0] frm, input logic [2:0] mcounteren);
 csr      <= '{user_mode, tw, frm, mcounteren};
 arch_csr  = '{user_mode, tw, frm, mcounteren};
 @(posedge clk);
 #1;
endtask

// The examples of ID spec 10.1, with the numbers written by hand
task automatic test_examples ();
 run("add x3, x1, x2",     '{32'h002081B3}, '{});
 expect_true("add",   last.ctrl.alu_op == ALU_ADD && last.ctrl.alu_src_a == SRC_A_RS1 && last.ctrl.alu_src_b == SRC_B_RS2 &&
                      last.ctrl.reg_write && last.rd == 3 && last.ctrl.wb_sel == WB_SEL_ALU);
 run("addi x3, x1, 5",     '{32'h00508193}, '{});
 expect_true("addi",  last.ctrl.alu_src_b == SRC_B_IMM && last.imm == 5 && last.ctrl.reg_write);
 run("lw x5, 8(x6)",       '{32'h00832283}, '{});
 expect_true("lw",    last.ctrl.mem_read && last.funct3 == 3'b010 && last.imm == 8 && last.ctrl.wb_sel == WB_SEL_MEM);
 run("sw x5, 8(x6)",       '{32'h00532423}, '{});
 expect_true("sw",    last.ctrl.mem_write && last.funct3 == 3'b010 && last.imm == 8 && !last.ctrl.reg_write);
 run("beq x1, x2, +16",    '{32'h00208863}, '{});
 expect_true("beq",   last.ctrl.branch && last.funct3 == 3'b000 && last.imm == 16 && !last.ctrl.reg_write);
 run("lui x3, 0x12345",    '{32'h123451B7}, '{});
 expect_true("lui",   last.ctrl.alu_op == ALU_PASS_B && last.ctrl.alu_src_a == SRC_A_ZERO && last.imm == 32'h12345000);
 run("addi x0, x1, 5",     '{32'h00508013}, '{});
 expect_true("rd=x0", !last.ctrl.reg_write && !last.exc.valid);
 run("0x00000000",         '{32'h00000000}, '{});
 expect_true("zero",  last.exc.valid && last.exc.cause == EXC_ILLEGAL_INSTR && last.exc.tval == 0 && last.ctrl == CTRL_NONE);
endtask

task automatic test_forwarding ();
 logic [31:0] user [3];                // reads x5 as rs1, as rs2 and as rs3
 logic [31:0] writer = op("addi", .rd(5), .rs1(1), .imm(7));
 user[0] = op("fmadd.s", .rd(6), .rs1(5), .rs2(2), .rs3(3));
 user[1] = op("fmadd.s", .rd(6), .rs1(1), .rs2(5), .rs3(3));
 user[2] = op("fmadd.s", .rd(6), .rs1(1), .rs2(2), .rs3(5));

 foreach (user[i])
  begin
   run("operand from EX",            '{writer, user[i]},                    '{1});
   run("operand from MEM",           '{writer, NOP, user[i]},               '{1, 1});
   run("operand from WB",            '{writer, NOP, NOP, user[i]},          '{1, 1, 1});
   run("operand from the registers", '{writer, NOP, NOP, NOP, user[i]},     '{1, 1, 1, 1});
   run("EX beats MEM and WB",        '{writer, writer, writer, user[i]},    '{1, 1, 1});
   run("MEM beats WB",               '{writer, writer, NOP, user[i]},       '{1, 1, 1});
   run("load then fused multiply-add", '{op("lw", .rd(5), .rs1(1)), user[i]}, '{2});
  end

 run("jalr uses the last result", '{writer, op("jalr", .rd(1), .rs1(5))},                           '{1});
 run("csrr then use, no stall",   '{op("csrrs", .rd(5), .imm('h340)), op("addi", .rd(6), .rs1(5))}, '{1});
endtask

task automatic test_x0 ();
 run("x0 is not forwarded",        '{op("addi", .rd(0), .rs1(1), .imm(5)), op("add", .rd(6), .rs1(0), .rs2(0))}, '{1});
 expect_true("x0 reads as 0",      last.rs1_data === 0 && last.rs2_data === 0);
 run("load to x0 does not stall",  '{op("lw", .rd(0), .rs1(1)), op("add", .rd(6), .rs1(0), .rs2(0))}, '{1});
 expect_true("x0 still reads as 0", last.rs1_data === 0 && last.rs2_data === 0);
endtask

task automatic test_load_use ();
 name_t       loads [16] = '{"lb", "lh", "lw", "lbu", "lhu", "lr.w", "sc.w", "amoswap.w", "amoadd.w", "amoxor.w",
                           "amoand.w", "amoor.w", "amomin.w", "amomax.w", "amominu.w", "amomaxu.w"};
 logic [31:0] load;

 foreach (loads[i])
  begin
   load = op(loads[i], .rd(5), .rs1(1));
   run($sformatf("%0s then use as rs1", loads[i]),     '{load, op("add", .rd(6), .rs1(5), .rs2(2))},      '{2});
   run($sformatf("%0s then use as rs2", loads[i]),     '{load, op("add", .rd(6), .rs1(1), .rs2(5))},      '{2});
   run($sformatf("%0s, nop, then use", loads[i]),      '{load, NOP, op("add", .rd(6), .rs1(5), .rs2(5))}, '{1, 1});
   run($sformatf("%0s then other register", loads[i]), '{load, op("add", .rd(6), .rs1(3), .rs2(4))},     '{1});
  end

 // Bits that look like x5 but are not a register: LUI, ADDI, CSRRWI, SRAI
 load = op("lw", .rd(5), .rs1(1));
 run("immediate bits of lui",     '{load, op("lui",    .rd(6), .rs1(5), .rs2(5))},           '{1});
 run("immediate bits of addi",    '{load, op("addi",   .rd(6), .rs1(1), .imm(5))},           '{1});
 run("immediate bits of csrrwi",  '{load, op("csrrwi", .rd(6), .rs1(5), .imm('h340))},       '{1});
 run("rs1 field of an illegal instruction", '{load, op("add", .rd(6), .rs1(5), .rs2(5)) | 32'h0800_0000}, '{1});
 expect_true("it is illegal",     last.exc.valid && last.ctrl == CTRL_NONE);

 // Late data adds its own cycles to the one load-use stall
 late_data = 1;
 run("load data arrives late",    '{load, op("add", .rd(6), .rs1(5), .rs2(5))},              '{2 + MEM_CYCLES});
 late_data = 0;
endtask

task automatic test_waiting ();
 logic [31:0] div = op("div", .rd(5), .rs1(1), .rs2(2));
 run("divide then use",           '{div, op("add", .rd(6), .rs1(5), .rs2(5))},               '{1 + EX_CYCLES});
 run("divide then other register", '{div, op("add", .rd(6), .rs1(1), .rs2(2))},              '{1 + EX_CYCLES});
 // The illegal instruction reaches WB while the add waits for the load
 run("a flush beats a stall",     '{32'h0, NOP, op("lw", .rd(5), .rs1(1)), op("add", .rd(6), .rs1(5), .rs2(5))}, '{1, 1});
endtask

task automatic test_status_csr ();
 logic [31:0] fadd_dyn = op("fadd.s", .rd(6), .rs1(1), .rs2(2), .rm(7));

 set_csr(.user_mode(0), .tw(0), .frm(0), .mcounteren(0));
 run("csrw frm, then dynamic rounding", '{op("csrrwi", .rs1(2), .imm('h002)), fadd_dyn}, '{4});
 expect_true("the new frm is used",     last.ctrl.fp_rm == RM_RDN && !last.exc.valid);
 run("csrw frm with a reserved value",  '{op("csrrwi", .rs1(5), .imm('h002)), fadd_dyn}, '{4});
 expect_true("the new frm is illegal",  last.exc.valid);
 run("csrr frm does not wait",          '{op("csrrs", .rd(5), .imm('h002)), NOP}, '{1});

 // mstatus.TW = bit 21. MRET goes to user mode, then the new TW makes WFI illegal.
 set_csr(.user_mode(0), .tw(0), .frm(0), .mcounteren(0));
 run("csrw mstatus, then mret",         '{op("lui", .rd(1), .rs1(0)) | 32'h0020_0000, op("csrrw", .rs1(1), .imm('h300)), op("mret")}, '{1, 4});
 run("wfi in user mode",                '{op("wfi")}, '{});
 expect_true("the new TW is used",      last.exc.valid && !last.ctrl.wfi);

 set_csr(.user_mode(0), .tw(0), .frm(0), .mcounteren(0));
 run("csrw mcounteren, then mret",      '{op("csrrwi", .rs1(1), .imm('h306)), op("mret")}, '{4});
 run("cycle in user mode",              '{op("csrrs", .rd(5), .imm('hC00))}, '{});
 expect_true("the new mcounteren is used", !last.exc.valid && last.ctrl.csr_re);
endtask

task automatic test_user_mode ();
 for (int user = 0; user < 2; user++)
  for (int tw = 0; tw < 2; tw++)
   begin
    set_csr(user, tw, 0, 0);
    run("wfi", '{op("wfi")}, '{});
    expect_true("wfi follows mstatus.TW", last.exc.valid == (user && tw) && last.ctrl.wfi == !(user && tw));
   end

 for (int user = 0; user < 2; user++)
  begin
   set_csr(user, 0, 0, 0);
   run("mret", '{op("mret")}, '{});
   expect_true("mret only in machine mode", last.exc.valid == user && last.ctrl.mret == !user);
  end

 for (int user = 0; user < 2; user++)
  for (int counters = 0; counters < 8; counters++)
   begin
    int address [4] = '{'hC00, 'hC80, 'hC02, 'hC82};             // cycle, cycleh, instret, instreth
    foreach (address[i])
     begin
      set_csr(user, 0, 0, counters);
      run("read a counter", '{op("csrrs", .rd(5), .imm(address[i]))}, '{});
      expect_true("mcounteren", last.exc.valid == (user && !counters[i < 2 ? 0 : 2]));
     end
   end
 set_csr(0, 0, 0, 0);
endtask

// =============================================================================
// 7. Run
// =============================================================================

// The random part must reach each of these cases at least once
string must_happen [$] = '{
  "load-use stall", "flush during a load-use stall", "flush while EX is busy", "flush during halt",
  "halt", "ID/EX holds", "interrupt", "trap, MRET or WFI", "taken branch or jump",
  "rs1 from EX", "rs1 from MEM", "rs1 from MEM (load)", "rs1 from WB", "rs1 from register file", "rs1 from x0",
  "rs2 from EX", "rs2 from MEM", "rs2 from MEM (load)", "rs2 from WB", "rs2 from register file", "rs2 from x0",
  "rs3 from EX", "rs3 from MEM", "rs3 from MEM (load)", "rs3 from WB", "rs3 from register file", "rs3 from x0"
};

initial
 begin
  int cycles;

  ref_init();
  if_id = '0;
  ex    = BUBBLE;
  mem   = BUBBLE;
  wb    = BUBBLE;
  csr   = '{0, 0, 0, 0};
  arch_csr = csr;
  irq   = 0;
  state = RUN;
  arch_regs[0] = 0;
  committed[0] = 0;

  repeat (3) @(posedge clk);
  #1;
  expect_true("reset gives a bubble", id_ex === ID_EX_BUBBLE);
  rst_n = 1;

  // Software writes all registers first, because they have no reset
  for (int r = 1; r < 32; r++) program_q.push_back(fetched(op("lui", .rd(r)) | ($urandom & 32'hFFFFF000)));
  repeat (40) @(posedge clk);
  #1;

  // Part 1
  test_examples();
  test_forwarding();
  test_x0();
  test_load_use();
  test_waiting();
  test_status_csr();
  test_user_mode();
  $display("tb_id_stage: %0d directed programs, %0d errors", directed, errors);

  // Part 2
  if (!$value$plusargs("cycles=%d", cycles)) cycles = 100_000;
  hits.delete();
  entered.delete();
  random_mode = 1;
  repeat (cycles) @(posedge clk);
  random_mode = 0;
  repeat (40) @(posedge clk);
  #1;

  $display("tb_id_stage: %0d random cycles, %0d instructions entered EX", cycles, entered.size());
  foreach (must_happen[i])
   begin
    $display("   %-32s %8d", must_happen[i], hits.exists(must_happen[i]) ? hits[must_happen[i]] : 0);
    if (!hits.exists(must_happen[i])) fail({"this case never happened: ", must_happen[i]});
   end

  $display("tb_id_stage: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
