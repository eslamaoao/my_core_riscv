// -----------------------------------------------------------------------------
// File   : apb_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : UVM agent that reads and writes registers over APB
// -----------------------------------------------------------------------------
//   apb_item       one read or write
//   apb_driver     setup cycle, access cycle, done
//   apb_agent      puts them together
//   apb_adapter    translates between the register model and apb_item
//
// Address 0x000 to 0x0FF is the interrupt controller, 0x100 to 0x10F is the timer.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package apb_pkg;

import uvm_pkg::*;

// =============================================================================
// Item
// =============================================================================

class apb_item extends uvm_sequence_item;
  rand bit [8:0]  address;
  rand bit        write;
  rand bit [3:0]  bytes;               // which bytes are written
  rand bit [31:0] data;

  constraint whole_words {address[1:0] == 2'b00;}

  `uvm_object_utils_begin(apb_item)
    `uvm_field_int(address, UVM_ALL_ON)
    `uvm_field_int(write,   UVM_ALL_ON)
    `uvm_field_int(bytes,   UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(data,    UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "apb_item");
    super.new(name);
  endfunction
endclass

// =============================================================================
// Driver
// =============================================================================

class apb_driver extends uvm_driver #(apb_item);
  `uvm_component_utils(apb_driver)

  virtual apb_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    forever
     begin
      seq_item_port.get_next_item(req);

      @(vif.driver_cb);                          // setup
      vif.driver_cb.psel_clic  <= !req.address[8];
      vif.driver_cb.psel_timer <=  req.address[8];
      vif.driver_cb.penable    <= 1'b0;
      vif.driver_cb.pwrite     <= req.write;
      vif.driver_cb.paddr      <= req.address[7:0];
      vif.driver_cb.pstrb      <= req.write ? req.bytes : 4'b0000;
      vif.driver_cb.pwdata     <= req.data;

      @(vif.driver_cb);                          // access
      vif.driver_cb.penable    <= 1'b1;
      do @(vif.driver_cb); while (!vif.driver_cb.pready);
      if (!req.write) req.data = vif.driver_cb.prdata;

      vif.driver_cb.psel_clic  <= 1'b0;
      vif.driver_cb.psel_timer <= 1'b0;
      vif.driver_cb.penable    <= 1'b0;
      seq_item_port.item_done();
     end
  endtask
endclass

// =============================================================================
// Agent
// =============================================================================

typedef uvm_sequencer #(apb_item) apb_sequencer;

class apb_agent extends uvm_agent;
  `uvm_component_utils(apb_agent)

  apb_sequencer sequencer;
  apb_driver    driver;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sequencer = apb_sequencer::type_id::create("sequencer", this);
    driver    = apb_driver::type_id::create("driver", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "vif", driver.vif)) `uvm_fatal("CONFIG", "no interface")
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass

// =============================================================================
// Adapter for the register model
// =============================================================================

class apb_adapter extends uvm_reg_adapter;
  `uvm_object_utils(apb_adapter)

  function new(string name = "apb_adapter");
    super.new(name);
    supports_byte_enable = 1;
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    apb_item item = apb_item::type_id::create("item");
    item.address = rw.addr[8:0];
    item.write   = (rw.kind == UVM_WRITE);
    item.bytes   = rw.byte_en[3:0];
    item.data    = rw.data[31:0];
    return item;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    apb_item item;
    if (!$cast(item, bus_item)) `uvm_fatal("APB", "this is not an APB item")
    rw.kind    = item.write ? UVM_WRITE : UVM_READ;
    rw.addr    = item.address;
    rw.data    = item.data;
    rw.byte_en = item.bytes;
    rw.status  = UVM_IS_OK;
  endfunction
endclass

endpackage
