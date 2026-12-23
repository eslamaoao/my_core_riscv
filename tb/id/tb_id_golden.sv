// -----------------------------------------------------------------------------
// File   : tb_id_golden.sv
// Owner  : Eslam Ashraf
// Brief  : Compares the ID stage with the golden model: the HTML explorers
// -----------------------------------------------------------------------------
// golden.js runs the explorers and writes one line per clock cycle: what goes into
// ID, and what must come out. This test gives the same inputs to the RTL and
// compares id_stall and every signal of the ID/EX record.
//
// A mismatch looks like this:
//
//   MISMATCH  core explorer, program "16-bit instructions and a split fetch", cycle 6
//             ID add x3, x0, x2 | EX add x2, x1, x1
//             rs1_data     golden 00000006   RTL 00000005
//
// "The ADD in EX got the wrong value for rs1." To see what should happen, open the
// page, choose the program and go to the cycle. For the ID explorer, the message
// has the name of the corner case.
//
// "x" in the file has two meanings. As an input: there is no valid value in this
// cycle, so ID must not use it. As an output: the golden model does not care.
//
// To run it: tb/id/run.do
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_id_golden;

import core_pkg::*;

// -----------------------------------------------------------------------------
// The design
// -----------------------------------------------------------------------------

logic        clk   = 1'b0;
logic        rst_n = 1'b0;

always #5 clk = ~clk;                  // 100 MHz

if_id_t      if_id;
logic [31:0] ex_result;
logic        ex_busy;
logic        mem_reg_write;
logic [4:0]  mem_rd;
logic [31:0] mem_result;
logic        wb_we;
logic [4:0]  wb_rd;
logic [31:0] wb_data;
logic        flush;
logic        halt;
logic        id_ex_hold;
logic        id_ex_bubble;
logic [1:0]  priv_mode;
logic [2:0]  frm;
logic        mstatus_tw;
logic [2:0]  mcounteren;
logic        id_stall;
id_ex_t      id_ex;

id_stage u_dut
(
  .i_clk           (clk),
  .i_rst_n         (rst_n),
  .i_if_id         (if_id),
  .i_ex_result     (ex_result),
  .i_ex_busy       (ex_busy),
  .i_mem_reg_write (mem_reg_write),
  .i_mem_rd        (mem_rd),
  .i_mem_result    (mem_result),
  .i_wb_we         (wb_we),
  .i_wb_rd         (wb_rd),
  .i_wb_data       (wb_data),
  .i_flush         (flush),
  .i_halt          (halt),
  .i_id_ex_hold    (id_ex_hold),
  .i_id_ex_bubble  (id_ex_bubble),
  .i_priv_mode     (priv_mode_e'(priv_mode)),
  .i_frm           (frm),
  .i_mstatus_tw    (mstatus_tw),
  .i_mcounteren    (mcounteren),
  .o_id_stall      (id_stall),
  .o_id_ex         (id_ex)
);

bind id_stage id_stage_sva u_sva (.*);  // the assertions, see id_stage_sva.sv

// -----------------------------------------------------------------------------
// Read one clock cycle of the golden model
// -----------------------------------------------------------------------------

localparam int FIELDS = 72;            // 26 inputs, id_stall, 45 signals of the record

int          file;
string       title;                    // the program, or the group of situations
int          cycle;
string       comment;                  // the instructions in ID and EX
logic        golden_stall;
id_ex_t      golden;
int          tests  = 0;
int          cycles = 0;

// Reads one line. more = 0 at the end of the file.
task automatic read_cycle (output logic more);
 string first;
 int    n;

 more = 1'b1;
 n    = $fscanf(file, " %s", first);

 while (first == "#" || first == "TEST")
  begin
   if (first == "#")
    begin
     n = $fgets(comment, file);                                  // the list of the signals
    end
   else
    begin
     n     = $fgets(title, file);
     title = title.substr(1, title.len() - 2);                   // without space and end of line
     tests++;
     rst_n = 1'b0;
     @(posedge clk);
     #1;
     rst_n = 1'b1;
    end
   n = $fscanf(file, " %s", first);
  end

 if (first == "END")
  begin
   more = 1'b0;
   return;
  end

 n = $sscanf(first, "%d", cycle);

 // What goes into ID
 n  = $fscanf(file, "%h %h %h %h %h", if_id.valid, if_id.pc, if_id.instr, if_id.instr_orig, if_id.is_compressed);
 n += $fscanf(file, "%h %h %h %h %h", if_id.illegal_c, if_id.fetch_fault, if_id.fault_addr, if_id.fault_cause, if_id.fault_vec);
 n += $fscanf(file, "%h %h", ex_result, ex_busy);
 n += $fscanf(file, "%h %h %h", mem_reg_write, mem_rd, mem_result);
 n += $fscanf(file, "%h %h %h", wb_we, wb_rd, wb_data);
 n += $fscanf(file, "%h %h %h %h", flush, halt, id_ex_hold, id_ex_bubble);
 n += $fscanf(file, "%h %h %h %h", priv_mode, frm, mstatus_tw, mcounteren);

 // What must come out
 n += $fscanf(file, "%h", golden_stall);
 n += $fscanf(file, "%h %h %h", golden.valid, golden.pc, golden.pc_link);
 n += $fscanf(file, "%h %h %h %h", golden.rs1_data, golden.rs2_data, golden.rs3_data, golden.imm);
 n += $fscanf(file, "%h %h", golden.rd, golden.funct3);
 n += $fscanf(file, "%h %h %h", golden.ctrl.alu_op, golden.ctrl.alu_src_a, golden.ctrl.alu_src_b);
 n += $fscanf(file, "%h %h %h", golden.ctrl.branch, golden.ctrl.jal, golden.ctrl.jalr);
 n += $fscanf(file, "%h %h %h %h %h", golden.ctrl.md_en, golden.ctrl.md_op, golden.ctrl.fp_en, golden.ctrl.fp_op, golden.ctrl.fp_rm);
 n += $fscanf(file, "%h %h", golden.ctrl.mem_read, golden.ctrl.mem_write);
 n += $fscanf(file, "%h %h %h %h", golden.ctrl.amo_en, golden.ctrl.amo_op, golden.ctrl.amo_aq, golden.ctrl.amo_rl);
 n += $fscanf(file, "%h %h %h %h", golden.ctrl.csr_en, golden.ctrl.csr_op, golden.ctrl.csr_imm, golden.ctrl.csr_status);
 n += $fscanf(file, "%h %h %h", golden.ctrl.csr_addr, golden.ctrl.csr_we, golden.ctrl.csr_re);
 n += $fscanf(file, "%h %h", golden.ctrl.reg_write, golden.ctrl.wb_sel);
 n += $fscanf(file, "%h %h", golden.ctrl.fence, golden.ctrl.fence_i);
 n += $fscanf(file, "%h %h %h %h", golden.ctrl.ecall, golden.ctrl.ebreak, golden.ctrl.mret, golden.ctrl.wfi);
 n += $fscanf(file, "%h %h %h %h", golden.exc.valid, golden.exc.cause, golden.exc.tval, golden.exc.vec);
 if (n != FIELDS) $fatal(1, "golden.txt: test \"%s\", cycle %0d is not complete", title, cycle);

 n       = $fgets(comment, file);
 comment = comment.substr(3, comment.len() - 2);                 // without " # " and end of line
endtask

// -----------------------------------------------------------------------------
// Compare it with the RTL
// -----------------------------------------------------------------------------

int errors      = 0;
int last_report = -1;                  // the cycle of the last message

function automatic void mismatch (input string signal, input logic [31:0] want, input logic [31:0] got);
 errors++;
 if (errors > 40) return;
 if (last_report != cycles)
  begin
   $display("MISMATCH  %s, cycle %0d", title, cycle);
   $display("          %s", comment);
  end
 $display("          %-12s golden %h   RTL %h", signal, want, got);
 last_report = cycles;
endfunction

// An x in the golden value fits everything. An x from the RTL fits nothing else.
`define COMPARE(signal) \
 if ((id_ex.signal ==? golden.signal) !== 1'b1) mismatch(`"signal`", golden.signal, id_ex.signal);

task automatic compare ();
 if (id_stall !== golden_stall) mismatch("id_stall", golden_stall, id_stall);

 `COMPARE(valid)
 `COMPARE(pc)
 `COMPARE(pc_link)
 `COMPARE(rs1_data)
 `COMPARE(rs2_data)
 `COMPARE(rs3_data)
 `COMPARE(imm)
 `COMPARE(rd)
 `COMPARE(funct3)

 `COMPARE(ctrl.alu_op)
 `COMPARE(ctrl.alu_src_a)
 `COMPARE(ctrl.alu_src_b)
 `COMPARE(ctrl.branch)
 `COMPARE(ctrl.jal)
 `COMPARE(ctrl.jalr)
 `COMPARE(ctrl.md_en)
 `COMPARE(ctrl.md_op)
 `COMPARE(ctrl.fp_en)
 `COMPARE(ctrl.fp_op)
 `COMPARE(ctrl.fp_rm)
 `COMPARE(ctrl.mem_read)
 `COMPARE(ctrl.mem_write)
 `COMPARE(ctrl.amo_en)
 `COMPARE(ctrl.amo_op)
 `COMPARE(ctrl.amo_aq)
 `COMPARE(ctrl.amo_rl)
 `COMPARE(ctrl.csr_en)
 `COMPARE(ctrl.csr_op)
 `COMPARE(ctrl.csr_imm)
 `COMPARE(ctrl.csr_status)
 `COMPARE(ctrl.csr_addr)
 `COMPARE(ctrl.csr_we)
 `COMPARE(ctrl.csr_re)
 `COMPARE(ctrl.reg_write)
 `COMPARE(ctrl.wb_sel)
 `COMPARE(ctrl.fence)
 `COMPARE(ctrl.fence_i)
 `COMPARE(ctrl.ecall)
 `COMPARE(ctrl.ebreak)
 `COMPARE(ctrl.mret)
 `COMPARE(ctrl.wfi)

 `COMPARE(exc.valid)
 `COMPARE(exc.cause)
 `COMPARE(exc.tval)
 `COMPARE(exc.vec)
endtask

// -----------------------------------------------------------------------------
// Run
// -----------------------------------------------------------------------------

initial
 begin
  string name;
  logic  more;

  if (!$value$plusargs("golden=%s", name)) name = "build/id/golden.txt";
  file = $fopen(name, "r");
  if (file == 0) $fatal(1, "cannot open %s: run golden.js first", name);

  read_cycle(more);
  while (more)
   begin
    #4;                                // the outputs are stable now
    compare();
    cycles++;
    @(posedge clk);
    #1;
    read_cycle(more);
   end

  $display("tb_id_golden: %0d tests, %0d clock cycles compared with the HTML explorers", tests, cycles);
  $display("tb_id_golden: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
