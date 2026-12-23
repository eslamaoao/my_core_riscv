// -----------------------------------------------------------------------------
// File   : tb_id_decoder.sv
// Owner  : Eslam Ashraf
// Brief  : Exhaustive test of decoder, exception check and immediate generator
// Spec   : ID stage specification, section 12 (first item)
// -----------------------------------------------------------------------------
// "Every encoding in section 4 decodes legal, every other encoding decodes
// illegal." The test tries all values of the bits that decide this and compares
// every output with the reference model.
//
//   Part 1   every instruction with one wrong bit                    11,520
//   Part 2   all values of funct7, rs2, funct3 and opcode         4,194,304
//   Part 3   all SYSTEM instructions with funct3 = 000            4,194,304
//   Part 4   all CSR addresses, instructions, modes, counters     1,572,864
//   Part 5   random legal instructions, and random flags from IF  1,500,000
//
// To run it: tb/id/run.do
//
// The complete test takes about 10 minutes, so parts 2 to 5 can be cut into
// slices. With the options +slice=3 +slices=7, a simulation does slice 3 of 0 to
// 6. All slices together are the complete test, and they can run at the same
// time. One small slice is a quick check. Take an odd number of slices: with an
// even number, one slice does not see all opcodes.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_id_decoder;

import core_pkg::*;
import id_pkg::*;
import id_ref_pkg::*;
import riscv_opcodes_pkg::*;

// -----------------------------------------------------------------------------
// The blocks under test, connected as in id_stage.sv
// -----------------------------------------------------------------------------

if_id_t      if_id;
csr_state_t  csr;

ctrl_t       ctrl;
exc_t        exc;
logic [31:0] imm;
imm_sel_e    imm_sel;
logic        uses_rs1;
logic        uses_rs2;
logic        uses_rs3;
logic        uses_rm;
logic        unknown;

id_decoder u_decoder
(
  .i_instr    (if_id.instr),
  .i_frm      (csr.frm),
  .o_ctrl     (ctrl),
  .o_imm_sel  (imm_sel),
  .o_uses_rs1 (uses_rs1),
  .o_uses_rs2 (uses_rs2),
  .o_uses_rs3 (uses_rs3),
  .o_uses_rm  (uses_rm),
  .o_unknown  (unknown)
);

id_exception u_exception
(
  .i_if_id      (if_id),
  .i_ctrl       (ctrl),
  .i_uses_rm    (uses_rm),
  .i_unknown    (unknown),
  .i_priv_mode  (csr.user_mode ? PRIV_U : PRIV_M),
  .i_frm        (csr.frm),
  .i_mstatus_tw (csr.tw),
  .i_mcounteren (csr.mcounteren),
  .o_exc        (exc)
);

id_imm_gen u_imm_gen
(
  .i_instr   (if_id.instr[31:7]),
  .i_imm_sel (imm_sel),
  .o_imm     (imm)
);

// -----------------------------------------------------------------------------
// One check
// -----------------------------------------------------------------------------

longint unsigned checks = 0;
longint unsigned legal  = 0;
int              errors = 0;
int unsigned     seen [NUM_INSTR];     // how often each instruction was legal

int unsigned     slice  = 0;           // this simulation does slice 0, 1, 2 ...
int unsigned     slices = 1;           // ... of this many

task automatic check ();
 answer_t want;

 #1;
 want = ref_answer(if_id, csr);
 checks++;

 if (exc !== want.exc)
  begin
   report("exception", $sformatf("%p", exc), $sformatf("%p", want.exc));
  end

 // The control values matter only for an instruction that does not trap.
 // id_stage.sv clears them for the others (tested in tb_id_stage.sv).
 if (!want.exc.valid)
  begin
   legal++;
   seen[want.row]++;
   if (ctrl !== want.ctrl)
     report("control", $sformatf("%p", ctrl), $sformatf("%p", want.ctrl));
   if (imm !== want.imm)
     report("immediate", $sformatf("%h", imm), $sformatf("%h", want.imm));
   if ({uses_rs1, uses_rs2, uses_rs3} !== {want.rs1, want.rs2, want.rs3})
     report("registers read", $sformatf("%b%b%b", uses_rs1, uses_rs2, uses_rs3),
                              $sformatf("%b%b%b", want.rs1, want.rs2, want.rs3));
  end
endtask

function automatic void report (input string what, input string got, input string want);
 errors++;
 if (errors <= 10)
   $display("ERROR  instr %h (%0s) user=%b tw=%b frm=%0d mcounteren=%b: %s\n         got  %s\n         want %s",
            if_id.instr, name_of(if_id.instr),
            csr.user_mode, csr.tw, csr.frm, csr.mcounteren, what, got, want);
endfunction

// -----------------------------------------------------------------------------
// Stimulus
// -----------------------------------------------------------------------------

// A real 32-bit instruction with nothing wrong in IF, and a random CSR state
function automatic void set_instr (input logic [31:0] instr);
 if_id            = '0;
 if_id.valid      = 1'b1;
 if_id.instr      = instr;
 if_id.instr_orig = instr;
 {csr.user_mode, csr.tw, csr.frm, csr.mcounteren} = $urandom;
endfunction

// The most likely mistake is a row of the decoder that accepts too much, and the
// instructions next to a legal one find it.
task automatic part_1 ();
 for (int row = 0; row < NUM_INSTR; row++)
  for (int i = 0; i < 4 * 32; i++)
   begin
    set_instr(instr_of_row(row, $urandom) ^ (32'b1 << (i % 32)));
    check();
   end
endtask

task automatic part_2 ();
 logic [31:0] instr;
 for (int unsigned i = slice; i < 2**22; i += slices)
  begin
   instr = $urandom;                                             // rs1 and rd
   {instr[31:25], instr[24:20], instr[14:12], instr[6:0]} = i[21:0];
   set_instr(instr);
   check();
  end
endtask

task automatic part_3 ();
 for (int unsigned i = slice; i < 2**22; i += slices)
  begin
   set_instr({i[21:10], i[9:5], 3'b000, i[4:0], 7'b1110011});
   check();
  end
endtask

task automatic part_4 ();
 logic [2:0] f3  [6] = '{3'd1, 3'd2, 3'd3, 3'd5, 3'd6, 3'd7};
 logic [4:0] rs1;
 logic [4:0] rd;
 for (int unsigned addr = slice; addr < 4096; addr += slices)
  foreach (f3[k])
   for (int i = 0; i < 64; i++)
    begin
     rs1 = i[0] ? $urandom_range(1, 31) : 0;
     rd  = i[1] ? $urandom_range(1, 31) : 0;
     set_instr({addr[11:0], rs1, f3[k], rd, 7'b1110011});
     csr.user_mode  = i[2];
     csr.mcounteren = i[5:3];
     check();
    end
endtask

task automatic part_5 ();
 // Every legal instruction many times. Its free bits are random, so all rm and
 // frm values and all immediate bits are covered.
 for (int unsigned i = slice; i < 1_000_000; i += slices)
  begin
   set_instr(instr_of_row($urandom_range(0, NUM_INSTR - 1), $urandom));
   check();
  end

 // Flags from IF: compressed, reserved 16-bit encoding, failed fetch
 for (int unsigned i = slice; i < 500_000; i += slices)
  begin
   if ($urandom_range(0, 3) == 0) set_instr($urandom);
   else                           set_instr(instr_of_row($urandom_range(0, NUM_INSTR - 1), $urandom));
   if_id.is_compressed = $urandom;
   if_id.instr_orig    = $urandom;
   if_id.illegal_c     = if_id.is_compressed && ($urandom_range(0, 3) == 0);
   if_id.fetch_fault   = ($urandom_range(0, 3) == 0);
   if_id.fault_addr    = $urandom;
   if_id.fault_cause   = $urandom;
   if_id.fault_vec     = $urandom;
   check();
  end
endtask

// -----------------------------------------------------------------------------
// Run
// -----------------------------------------------------------------------------

initial
 begin
  void'($value$plusargs("slice=%d",  slice));
  void'($value$plusargs("slices=%d", slices));
  ref_init();

  part_1();
  part_2();
  part_3();
  part_4();
  part_5();

  // Every one of the 90 instructions must have been legal at least once
  foreach (seen[i])
   if (seen[i] == 0)
    begin
     errors++;
     $display("ERROR  %0s was never decoded as legal", name_of(instr_of_row(i, 0)));
    end

  $display("tb_id_decoder: slice %0d of %0d, %0d instructions checked, %0d of them legal",
           slice, slices, checks, legal);
  $display("tb_id_decoder: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
