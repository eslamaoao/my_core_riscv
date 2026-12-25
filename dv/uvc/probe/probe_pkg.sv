// -----------------------------------------------------------------------------
// File   : probe_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Looks into the core: all compared signals, and direct access to its memories
// -----------------------------------------------------------------------------
//   dut_access       what a component may do with the inside of the design. The testbench top
//                    implements it, because only a module can use names like dut.u_core.if_pc.
//   probe_cycle      all signals of one clock cycle
//   probe_monitor    makes one probe_cycle in every clock cycle and gives it to everybody
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"
`include "tb/core/compared_signals.svh"

// Counts the signals in the list
`define COUNT_ONE(NAME, SIGNAL) + 1

package probe_pkg;

import uvm_pkg::*;
import core_pkg::*;

localparam int CSRS    = 0 `CSR_LIST(COUNT_ONE);
localparam int SIGNALS = CSRS `SIGNAL_LIST_1(COUNT_ONE) `SIGNAL_LIST_2(COUNT_ONE) `SIGNAL_LIST_3(COUNT_ONE);

// =============================================================================
// One clock cycle of the core
// =============================================================================

class probe_cycle extends uvm_sequence_item;
  `uvm_object_utils(probe_cycle)

  int          cycle;                  // 0 is the first one after the reset
  logic [63:0] value [SIGNALS];        // first the CSRs, then the signals

  // The pipeline registers, for messages and for the coverage
  if_id_t      if_id;
  id_ex_t      id_ex;
  ex_mem_t     ex_mem;
  mem_wb_t     mem_wb;

  // More for the coverage
  logic [2:0] [2:0] forwarded;         // rs1, rs2, rs3 of the instruction in ID: from EX, MEM, WB
  logic [7:0]  broken_rules;           // of the load/store unit, see lsu_split.sv
  logic        itcm_corrected;         // reports of bit errors
  logic        itcm_failed;
  logic [31:0] itcm_error_address;
  logic        dtcm_corrected;
  logic        dtcm_failed;
  logic [31:0] dtcm_error_address;

  function new(string name = "probe_cycle");
    super.new(name);
  endfunction
endclass

// =============================================================================
// Access to the inside of the design
// =============================================================================

virtual class dut_access;
  string names [SIGNALS];              // of the compared signals

  // Reads all signals of this moment
  pure virtual function void sample(probe_cycle now);

  // Where the core starts, and where traps go before the program sets mtvec
  pure virtual function void         start_at(logic [31:0] address, logic [31:0] trap_address);

  // Memories. Every address works: the function finds the right memory.
  pure virtual function void         clear_memories();
  pure virtual function void         write_word(logic [31:0] address, logic [31:0] data);
  pure virtual function logic [31:0] read_word(logic [31:0] address);
  pure virtual function void         flip_bits(logic [31:0] address, int bits);

  // Registers. Only used right after the reset, for programs that start with other values.
  pure virtual function void         write_register(int number, logic [31:0] data);
  pure virtual function logic [31:0] read_register(int number);
  pure virtual function void         write_csrs(logic [31:0] csr [CSRS]);
  pure virtual function void         write_interrupt_settings(int number, logic [31:0] data);

  // Place of a signal in the list
  function int index(string name);
    foreach (names[k]) if (names[k] == name) return k;
    `uvm_fatal("PROBE", {"there is no signal ", name})
  endfunction
endclass

// =============================================================================
// Monitor
// =============================================================================

class probe_monitor extends uvm_monitor;
  `uvm_component_utils(probe_monitor)

  virtual clk_rst_if                 clk_rst;
  dut_access                         dut;
  uvm_analysis_port #(probe_cycle)   cycles;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cycles = new("cycles", this);
  endfunction

  // In the middle of the cycle all signals are stable.
  task run_phase(uvm_phase phase);
    forever
     begin
      @(negedge clk_rst.clk);
      if (clk_rst.rst_n)
       begin
        probe_cycle now = probe_cycle::type_id::create("now");
        now.cycle = clk_rst.cycle;
        dut.sample(now);
        cycles.write(now);
       end
     end
  endtask
endclass

endpackage
