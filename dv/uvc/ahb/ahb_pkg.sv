// -----------------------------------------------------------------------------
// File   : ahb_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : UVM agent that plays the devices on an AHB-Lite bus
// -----------------------------------------------------------------------------
//   ahb_item         one transfer: what the master wants, and how the device answers
//   ahb_memory       what is behind the bus. The environment says what is where.
//   ahb_answer_seq   decides how a device answers. This is the place to change for a test.
//   ahb_driver       gives the answers on the bus
//   ahb_monitor      collects complete transfers and checks the rules of the bus
//   ahb_agent        puts them together
//
// The master decides when something happens, so the agent works the other way round:
//
//   bus --> driver -- request --> sequencer --> sequence -- answer --> driver --> bus
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package ahb_pkg;

import uvm_pkg::*;
import dice_pkg::*;

// =============================================================================
// Item
// =============================================================================

typedef enum
{
  OKAY,                                // everything is fine
  ERROR,                               // HRESP = 1
  DEAD                                 // the device never answers
} ahb_answer_e;

class ahb_item extends uvm_sequence_item;
  // What the master wants
  bit [31:0]        address;
  bit               write;
  bit [2:0]         size;              // 0 byte, 1 half-word, 2 word
  bit               lock;
  bit               machine;           // machine mode, not user mode
  bit [31:0]        data;              // write data or read data, filled in at the end
  int               cycle;             // in which the address was accepted

  // How the device answers
  rand int          waits;             // waiting cycles
  rand ahb_answer_e answer;

  // A store of a byte or half-word can be one half of a bigger store. The core sees both as
  // one access: it may not take more than 16 cycles, and it fails as a whole. So such a
  // transfer is never very slow, and never ends with an error.
  constraint in_time   {waits inside {[0:16]};}
  constraint two_steps {(answer == ERROR) -> (waits >= 1);}
  constraint halves    {(write && (size < 2)) -> (waits <= 7) && (answer != ERROR);}
  constraint mostly    {answer dist {OKAY := 94, ERROR := 4, DEAD := 2};}

  `uvm_object_utils_begin(ahb_item)
    `uvm_field_int(address, UVM_ALL_ON)
    `uvm_field_int(write,   UVM_ALL_ON)
    `uvm_field_int(size,    UVM_ALL_ON)
    `uvm_field_int(data,    UVM_ALL_ON)
    `uvm_field_int(waits,   UVM_ALL_ON | UVM_DEC)
    `uvm_field_enum(ahb_answer_e, answer, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "ahb_item");
    super.new(name);
  endfunction

  function void throw_dice();
    bit half = write && (size < 2);

    answer = chance(94) ? OKAY : chance(33) ? DEAD : ERROR;
    waits  = chance(70) ? between(0, 3) : between(0, 16);
    if (half && (answer == ERROR))       answer = OKAY;
    if (half && (waits > 7))             waits  = 7;
    if ((answer == ERROR) && (waits < 1)) waits = 1;
  endfunction
endclass

// =============================================================================
// What is behind the bus
// =============================================================================

virtual class ahb_memory extends uvm_object;
  function new(string name = "ahb_memory");
    super.new(name);
  endfunction

  // 0 = another device on the bus answers this address
  pure virtual function bit        is_mine(bit [31:0] address);
  pure virtual function bit [31:0] read   (bit [31:0] address);
  pure virtual function void       write  (bit [31:0] address, bit [3:0] bytes, bit [31:0] data);
endclass

// =============================================================================
// Sequencer and the basic sequence
// =============================================================================

class ahb_sequencer extends uvm_sequencer #(ahb_item);
  `uvm_component_utils(ahb_sequencer)

  uvm_tlm_analysis_fifo #(ahb_item) requests;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    requests = new("requests", this);
  endfunction
endclass

// Answers every request. A test changes only the function choose().
class ahb_answer_seq extends uvm_sequence #(ahb_item);
  `uvm_object_utils(ahb_answer_seq)
  `uvm_declare_p_sequencer(ahb_sequencer)

  function new(string name = "ahb_answer_seq");
    super.new(name);
  endfunction

  task body();
    forever
     begin
      ahb_item item;
      p_sequencer.requests.get(item);
      start_item(item);
      choose(item);
      finish_item(item);
     end
  endtask

  virtual function void choose(ahb_item item);
    item.waits  = 2;
    item.answer = OKAY;
  endfunction
endclass

// =============================================================================
// Driver
// =============================================================================

class ahb_driver extends uvm_driver #(ahb_item);
  `uvm_component_utils(ahb_driver)

  // Waiting cycles after which the master gives up
  localparam int LIMIT = 16;

  // A device of somebody else, the bridge to APB, always needs this many
  localparam int OTHER_WAITS = 1;

  virtual ahb_if                vif;
  ahb_memory                    memory;
  uvm_analysis_port #(ahb_item) requests;        // to the sequencer
  uvm_analysis_port #(ahb_item) answers;         // the answer is decided

  function new(string name, uvm_component parent);
    super.new(name, parent);
    requests = new("requests", this);
    answers  = new("answers", this);
  endfunction

  task run_phase(uvm_phase phase);
    ahb_item item = null;                        // transfer in its data phase
    int      left = 0;                           // its waiting cycles

    forever
     begin
      @(vif.slave_cb);
      if (!vif.rst_n)
       begin
        item = null;
       end
      else
       begin
        // 1. The data phase goes on, or it ends now
        if ((item != null) && (left == 0))
         begin
          if (item.write && (item.answer == OKAY))
           begin
            memory.write(item.address, strobe(item), vif.slave_cb.hwdata);
           end
          item = null;
         end
        else if (item != null)
         begin
          left--;
         end

        // 2. A new address is accepted when the bus is ready
        if (vif.slave_cb.hready && vif.slave_cb.htrans[1])
         begin
          ahb_item next = new_item();
          if (memory.is_mine(next.address))
           begin
            requests.write(next);
            seq_item_port.get_next_item(req);
            seq_item_port.item_done();
            if (req.answer == DEAD) req.waits = LIMIT + 1;
            item = req;
            left = req.waits;
           end
          else
           begin
            next.waits = OTHER_WAITS;
           end
          answers.write(next);
         end
       end
      drive(item, left);
     end
  endtask

  // The outputs for the next cycle
  function void drive(ahb_item item, int left);
    bit last = (item != null) && (left == 0);

    vif.slave_cb.hreadyout <= (item == null) || last;
    vif.slave_cb.hrespout  <= (item != null) && (item.answer == ERROR) && (left <= 1);
    vif.slave_cb.hrdataout <= (last && !item.write && (item.answer == OKAY)) ? memory.read(item.address)
                                                                             : 32'hDEAD_BEEF;
  endfunction

  function ahb_item new_item();
    new_item         = ahb_item::type_id::create("item");
    new_item.address = vif.slave_cb.haddr;
    new_item.write   = vif.slave_cb.hwrite;
    new_item.size    = vif.slave_cb.hsize;
    new_item.lock    = vif.slave_cb.hmastlock;
    new_item.machine = vif.slave_cb.hprot[1];
    new_item.cycle   = vif.slave_cb.cycle;
  endfunction

  function bit [3:0] strobe(ahb_item item);
    case (item.size)
     3'd0    : strobe = 4'b0001 << item.address[1:0];
     3'd1    : strobe = 4'b0011 << item.address[1:0];
     default : strobe = 4'b1111;
    endcase
  endfunction
endclass

// =============================================================================
// Monitor
// =============================================================================

class ahb_monitor extends uvm_monitor;
  `uvm_component_utils(ahb_monitor)

  virtual ahb_if                vif;
  uvm_analysis_port #(ahb_item) transfers;       // complete ones, with data and answer

  function new(string name, uvm_component parent);
    super.new(name, parent);
    transfers = new("transfers", this);
  endfunction

  task run_phase(uvm_phase phase);
    ahb_item     item = null;
    bit          was_waiting = 0;                // an address was there, and the bus was not ready
    logic [37:0] last_address;
    logic [37:0] address;

    forever
     begin
      @(vif.monitor_cb);
      if (!vif.rst_n)
       begin
        item        = null;
        was_waiting = 0;
       end
      else
       begin
        address = {vif.monitor_cb.haddr, vif.monitor_cb.hwrite, vif.monitor_cb.hsize,
                   vif.monitor_cb.hprot[1], vif.monitor_cb.hmastlock};

        // The master may only take its address back after it has given up
        if (was_waiting && ((item == null) || (item.waits <= ahb_driver::LIMIT)))
         begin
          rule(vif.monitor_cb.htrans[1] && (address === last_address), "the address stays until the bus is ready");
         end
        if (vif.monitor_cb.htrans[1]) check_address();
        was_waiting  = vif.monitor_cb.htrans[1] && !vif.monitor_cb.hready;
        last_address = address;

        if ((item != null) && !vif.monitor_cb.hready)
         begin
          item.waits++;
         end
        else
         begin
          if (item != null)
           begin
            item.data   = item.write ? vif.monitor_cb.hwdata : vif.monitor_cb.hrdata;
            item.answer = vif.monitor_cb.hresp ? ERROR : (item.waits > ahb_driver::LIMIT) ? DEAD : OKAY;
            transfers.write(item);
            item = null;
           end
          if (vif.monitor_cb.hready && vif.monitor_cb.htrans[1])
           begin
            item         = ahb_item::type_id::create("item");
            item.address = vif.monitor_cb.haddr;
            item.write   = vif.monitor_cb.hwrite;
            item.size    = vif.monitor_cb.hsize;
            item.lock    = vif.monitor_cb.hmastlock;
            item.machine = vif.monitor_cb.hprot[1];
            item.cycle   = vif.monitor_cb.cycle;
            item.waits   = 0;
           end
         end
       end
     end
  endtask

  function void check_address();
    rule(vif.monitor_cb.htrans == 2'b10, "only single transfers");
    rule(vif.monitor_cb.hburst == 3'b000, "no bursts");
    rule(vif.monitor_cb.hsize <= 3'd2, "1, 2 or 4 bytes");
    rule((vif.monitor_cb.haddr & ((32'd1 << vif.monitor_cb.hsize) - 1)) == 0, "the address fits the size");
    rule(!$isunknown({vif.monitor_cb.haddr, vif.monitor_cb.hwrite, vif.monitor_cb.hsize}), "nothing is unknown");
  endfunction

  function void rule(bit ok, string text);
    if (!ok) `uvm_error("AHB", {"broken rule: ", text})
  endfunction
endclass

// =============================================================================
// Agent
// =============================================================================

class ahb_agent extends uvm_agent;
  `uvm_component_utils(ahb_agent)

  ahb_sequencer sequencer;
  ahb_driver    driver;
  ahb_monitor   monitor;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    monitor = ahb_monitor::type_id::create("monitor", this);
    if (is_active == UVM_ACTIVE)
     begin
      sequencer = ahb_sequencer::type_id::create("sequencer", this);
      driver    = ahb_driver::type_id::create("driver", this);
     end
  endfunction

  function void connect_phase(uvm_phase phase);
    virtual ahb_if vif;

    if (!uvm_config_db #(virtual ahb_if)::get(this, "", "vif", vif)) `uvm_fatal("CONFIG", "no interface")
    monitor.vif = vif;
    if (is_active == UVM_ACTIVE)
     begin
      if (!uvm_config_db #(ahb_memory)::get(this, "", "memory", driver.memory)) `uvm_fatal("CONFIG", "no memory")
      driver.vif = vif;
      driver.requests.connect(sequencer.requests.analysis_export);
      driver.seq_item_port.connect(sequencer.seq_item_export);
     end
  endfunction
endclass

endpackage
