// -----------------------------------------------------------------------------
// File   : bit_error_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : UVM agent that turns around bits in the ITCM and the DTCM, as radiation would
// -----------------------------------------------------------------------------
//   bit_error_item     one word, and how many of its bits change
//   bit_error_driver   changes them in the memory of the design
//   bit_error_agent    puts them together
//
// Every word may be hit only once in a program. Two hits could change the same bit back, and
// the page counts hits, not bits. The driver takes care of that.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package bit_error_pkg;

import uvm_pkg::*;
import dice_pkg::*;
import probe_pkg::dut_access;

// =============================================================================
// Item
// =============================================================================

class bit_error_item extends uvm_sequence_item;
  rand bit [31:0] address;
  rand int        bits;                // 1 can be repaired, 2 can not
  rand int        delay;               // cycles to wait before

  int             cycle;               // filled in by the driver
  bit [31:0]      words [$];           // addresses to choose from

  constraint known_word {address inside {words};}
  constraint one_or_two {bits dist {1 := 2, 2 := 1};}
  constraint in_time    {delay inside {[1:200]};}

  `uvm_object_utils_begin(bit_error_item)
    `uvm_field_int(address, UVM_ALL_ON)
    `uvm_field_int(bits,    UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(delay,   UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "bit_error_item");
    super.new(name);
  endfunction

  function void throw_dice();
    address = words[between(0, words.size() - 1)];
    bits    = chance(67) ? 1 : 2;
    delay   = between(1, 200);
  endfunction
endclass

// =============================================================================
// Driver
// =============================================================================

class bit_error_driver extends uvm_driver #(bit_error_item);
  `uvm_component_utils(bit_error_driver)

  virtual clk_rst_if                  clk_rst;
  dut_access                          dut;
  uvm_analysis_port #(bit_error_item) done;

  bit hit [bit [31:0]];                // words that were already hit in this program

  function new(string name, uvm_component parent);
    super.new(name, parent);
    done = new("done", this);
  endfunction

  // For a new program
  function void forget();
    hit.delete();
  endfunction

  task run_phase(uvm_phase phase);
    forever
     begin
      seq_item_port.get(req);
      for (int n = req.delay; (n > 0) && clk_rst.rst_n; n--) @(posedge clk_rst.clk);
      #1;
      if (clk_rst.rst_n && !hit.exists(req.address))
       begin
        hit[req.address] = 1;
        req.cycle        = clk_rst.cycle;
        dut.flip_bits(req.address, req.bits);
        done.write(req);
       end
     end
  endtask
endclass

// =============================================================================
// Agent
// =============================================================================

typedef uvm_sequencer #(bit_error_item) bit_error_sequencer;

class bit_error_agent extends uvm_agent;
  `uvm_component_utils(bit_error_agent)

  bit_error_sequencer sequencer;
  bit_error_driver    driver;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sequencer = bit_error_sequencer::type_id::create("sequencer", this);
    driver    = bit_error_driver::type_id::create("driver", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual clk_rst_if)::get(this, "", "clk_rst", driver.clk_rst)) `uvm_fatal("CONFIG", "no clock")
    if (!uvm_config_db #(dut_access)::get(this, "", "dut", driver.dut)) `uvm_fatal("CONFIG", "no access to the design")
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass

endpackage
