// -----------------------------------------------------------------------------
// File   : irq_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : UVM agent for the interrupt lines
// -----------------------------------------------------------------------------
//   irq_item         some lines go up at the same time, and stay up for some cycles
//   irq_driver       moves the lines
//   irq_monitor      reports every line that goes up
//   irq_agent        puts them together
//
// The sequences that decide when an interrupt comes are in dv/env/rv_rt_seqs.svh.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package irq_pkg;

import uvm_pkg::*;
import dice_pkg::*;

// =============================================================================
// Item
// =============================================================================

class irq_item extends uvm_sequence_item;
  rand bit [63:0] lines;               // these go up
  rand int        delay;               // cycles to wait before that
  rand int        length;              // cycles that they stay up

  int             cycle;               // filled in by the monitor

  // The lines that the programs know. 17 is more urgent than 16, 18 has no own handler.
  constraint some_lines {lines inside {64'd1 << 16, 64'd1 << 17, 64'd1 << 18, 64'd3 << 16};}
  constraint in_time    {delay  inside {[1:300]};}
  constraint is_pulse   {length inside {[1:4]};}

  `uvm_object_utils_begin(irq_item)
    `uvm_field_int(lines,  UVM_ALL_ON)
    `uvm_field_int(delay,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(length, UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "irq_item");
    super.new(name);
  endfunction

  function void throw_dice();
    int number = between(0, 9);

    if (number < 4)      lines = 64'd1 << 16;
    else if (number < 7) lines = 64'd1 << 17;
    else if (number < 9) lines = 64'd1 << 18;
    else                 lines = 64'd3 << 16;

    delay  = between(1, 300);
    length = between(1, 4);
  endfunction
endclass

// =============================================================================
// Driver
// =============================================================================

class irq_driver extends uvm_driver #(irq_item);
  `uvm_component_utils(irq_driver)

  virtual irq_if                             vif;
  uvm_analysis_imp #(irq_item, irq_driver)   extra;        // items that must not wait, see write()

  int left [64];                       // cycles that each line still stays up

  function new(string name, uvm_component parent);
    super.new(name, parent);
    extra = new("extra", this);
  endfunction

  task run_phase(uvm_phase phase);
    fork
      take_items();
      move_lines();
    join
  endtask

  // A reset ends the program, so an item that still waits is thrown away.
  task take_items();
    forever
     begin
      seq_item_port.get(req);
      for (int n = req.delay; (n > 0) && vif.rst_n; n--) @(vif.driver_cb);
      if (vif.rst_n)
       begin
        raise(req);
        @(vif.driver_cb);
       end
     end
  endtask

  function void raise(irq_item item);
    foreach (left[id]) if (item.lines[id]) left[id] = item.length;
  endfunction

  // Somebody presses a button in the live view. This does not wait for the running sequence.
  function void write(irq_item item);
    raise(item);
  endfunction

  task move_lines();
    bit [63:0] next;

    forever
     begin
      @(vif.driver_cb);
      #0;                              // an item of this cycle still counts
      if (!vif.rst_n) left = '{default: 0};
      foreach (left[id])
       begin
        next[id] = (left[id] > 0);
        if (left[id] > 0) left[id]--;
       end
      if (next != vif.lines) vif.driver_cb.lines <= next;
     end
  endtask
endclass

// =============================================================================
// Monitor
// =============================================================================

class irq_monitor extends uvm_monitor;
  `uvm_component_utils(irq_monitor)

  virtual irq_if                  vif;
  uvm_analysis_port #(irq_item)   raised;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    raised = new("raised", this);
  endfunction

  task run_phase(uvm_phase phase);
    bit [63:0] last = '0;

    forever
     begin
      @(vif.monitor_cb);
      if (!vif.rst_n)
       begin
        last = '0;
       end
      else
       begin
        if ((vif.monitor_cb.lines & ~last) != '0)
         begin
          irq_item item = irq_item::type_id::create("item");
          item.lines = vif.monitor_cb.lines & ~last;
          item.cycle = vif.monitor_cb.cycle;
          raised.write(item);
         end
        last = vif.monitor_cb.lines;
       end
     end
  endtask
endclass

// =============================================================================
// Agent
// =============================================================================

typedef uvm_sequencer #(irq_item) irq_sequencer;

class irq_agent extends uvm_agent;
  `uvm_component_utils(irq_agent)

  irq_sequencer sequencer;
  irq_driver    driver;
  irq_monitor   monitor;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    monitor = irq_monitor::type_id::create("monitor", this);
    if (is_active == UVM_ACTIVE)
     begin
      sequencer = irq_sequencer::type_id::create("sequencer", this);
      driver    = irq_driver::type_id::create("driver", this);
     end
  endfunction

  function void connect_phase(uvm_phase phase);
    virtual irq_if vif;

    if (!uvm_config_db #(virtual irq_if)::get(this, "", "vif", vif)) `uvm_fatal("CONFIG", "no interface")
    monitor.vif = vif;
    if (is_active == UVM_ACTIVE)
     begin
      driver.vif = vif;
      driver.seq_item_port.connect(sequencer.seq_item_export);
     end
  endfunction
endclass

endpackage
