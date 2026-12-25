// -----------------------------------------------------------------------------
// File   : flash_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : UVM agent that plays the flash controller: lines for the instruction cache
// -----------------------------------------------------------------------------
//   flash_item       one line, and the time that each of its 8 words needs
//   flash_answer_seq decides these times
//   flash_driver     takes a request and gives the 8 words
//   flash_agent      puts them together
//
// Errors of the flash have their own test (tb/if/tb_if_icache.sv), because the page does not
// know them.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package flash_pkg;

import uvm_pkg::*;
import dice_pkg::*;
import ahb_pkg::ahb_memory;

// =============================================================================
// Item
// =============================================================================

class flash_item extends uvm_sequence_item;
  bit [31:0] address;
  rand int   delay [8];                // cycles from one word to the next

  constraint not_too_long {foreach (delay[k]) delay[k] inside {[1:30]};}

  `uvm_object_utils_begin(flash_item)
    `uvm_field_int(address, UVM_ALL_ON)
    `uvm_field_sarray_int(delay, UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "flash_item");
    super.new(name);
  endfunction

  function void throw_dice();
    foreach (delay[k]) delay[k] = chance(50) ? between(1, 3) : between(1, 30);
  endfunction
endclass

// The time until the next word, at the moment when it is decided
class flash_delay extends uvm_object;
  `uvm_object_utils(flash_delay)

  int cycle;
  int delay;

  function new(string name = "flash_delay");
    super.new(name);
  endfunction
endclass

// =============================================================================
// Sequencer and the basic sequence
// =============================================================================

class flash_sequencer extends uvm_sequencer #(flash_item);
  `uvm_component_utils(flash_sequencer)

  uvm_tlm_analysis_fifo #(flash_item) requests;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    requests = new("requests", this);
  endfunction
endclass

// Answers every request. A test changes only the function choose().
class flash_answer_seq extends uvm_sequence #(flash_item);
  `uvm_object_utils(flash_answer_seq)
  `uvm_declare_p_sequencer(flash_sequencer)

  function new(string name = "flash_answer_seq");
    super.new(name);
  endfunction

  task body();
    forever
     begin
      flash_item item;
      p_sequencer.requests.get(item);
      start_item(item);
      choose(item);
      finish_item(item);
     end
  endtask

  virtual function void choose(flash_item item);
    foreach (item.delay[k]) item.delay[k] = 20;
  endfunction
endclass

// =============================================================================
// Driver
// =============================================================================

class flash_driver extends uvm_driver #(flash_item);
  `uvm_component_utils(flash_driver)

  virtual flash_if                 vif;
  ahb_memory                       memory;
  uvm_analysis_port #(flash_item)  requests;     // to the sequencer
  uvm_analysis_port #(flash_item)  lines;        // the line will come like this
  uvm_analysis_port #(flash_delay) delays;       // the time of the next word is decided

  function new(string name, uvm_component parent);
    super.new(name, parent);
    requests = new("requests", this);
    lines    = new("lines", this);
    delays   = new("delays", this);
  endfunction

  task run_phase(uvm_phase phase);
    flash_item item = null;                      // the line that is on its way
    int        word = 0;                         // the next one of its 8 words
    int        left = 0;                         // cycles until it is there

    forever
     begin
      @(vif.driver_cb);
      if (!vif.rst_n)
       begin
        item = null;
       end
      else if (item == null)
       begin
        if (vif.driver_cb.request)
         begin
          flash_item next = flash_item::type_id::create("item");
          next.address = vif.driver_cb.address;
          requests.write(next);
          seq_item_port.get_next_item(req);
          seq_item_port.item_done();
          item = req;
          word = 0;
          left = item.delay[0];
          lines.write(item);
          tell(left);
         end
       end
      else
       begin
        left--;
        if (left == 0)                           // the word was there in this cycle
         begin
          word++;
          if (word == 8)
           begin
            item = null;
           end
          else
           begin
            left = item.delay[word];
            tell(left);
           end
         end
       end

      vif.driver_cb.grant <= (item == null);
      vif.driver_cb.valid <= (item != null) && (left == 1);
      vif.driver_cb.data  <= ((item != null) && (left == 1)) ? memory.read(item.address + 4*word) : 32'hDEAD_BEEF;
      vif.driver_cb.error <= 1'b0;
     end
  endtask

  function void tell(int delay);
    flash_delay item = flash_delay::type_id::create("delay");
    item.cycle = vif.driver_cb.cycle;
    item.delay = delay;
    delays.write(item);
  endfunction
endclass

// =============================================================================
// Agent
// =============================================================================

class flash_agent extends uvm_agent;
  `uvm_component_utils(flash_agent)

  flash_sequencer sequencer;
  flash_driver    driver;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sequencer = flash_sequencer::type_id::create("sequencer", this);
    driver    = flash_driver::type_id::create("driver", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual flash_if)::get(this, "", "vif", driver.vif)) `uvm_fatal("CONFIG", "no interface")
    if (!uvm_config_db #(ahb_memory)::get(this, "", "memory", driver.memory)) `uvm_fatal("CONFIG", "no memory")
    driver.requests.connect(sequencer.requests.analysis_export);
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass

endpackage
