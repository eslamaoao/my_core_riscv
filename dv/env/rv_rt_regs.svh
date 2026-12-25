// -----------------------------------------------------------------------------
// File   : rv_rt_regs.svh
// Owner  : Eslam Ashraf
// Brief  : UVM register model of the interrupt controller and the timer
// -----------------------------------------------------------------------------
//   address          register
//   0x000 to 0x0FC   one for each of the 64 interrupt sources
//   0x100, 0x104     mtime
//   0x108, 0x10C     mtimecmp
// -----------------------------------------------------------------------------

// One interrupt source
class source_reg extends uvm_reg;
  `uvm_object_utils(source_reg)

  rand uvm_reg_field level;            // how urgent
  rand uvm_reg_field edge_triggered;
  rand uvm_reg_field shv;              // has its own handler
  rand uvm_reg_field ie;               // switched on
  uvm_reg_field      ip;               // it waits. The hardware changes it.

  function new(string name = "source_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    level          = uvm_reg_field::type_id::create("level");
    edge_triggered = uvm_reg_field::type_id::create("edge_triggered");
    shv            = uvm_reg_field::type_id::create("shv");
    ie             = uvm_reg_field::type_id::create("ie");
    ip             = uvm_reg_field::type_id::create("ip");

    //                       parent size lsb access volatile reset has_reset is_rand byte
    level.configure         (this,  8,   24, "RW",  0,       0,    1,        1,      1);
    edge_triggered.configure(this,  1,   17, "RW",  0,       0,    1,        1,      0);
    shv.configure           (this,  1,   16, "RW",  0,       0,    1,        1,      0);
    ie.configure            (this,  1,   8,  "RW",  0,       0,    1,        1,      1);
    ip.configure            (this,  1,   0,  "RO",  1,       0,    1,        0,      1);
  endfunction
endclass

// Half of a 64-bit timer register
class timer_reg extends uvm_reg;
  `uvm_object_utils(timer_reg)

  rand uvm_reg_field value;
  bit                counts;           // the hardware changes it in every cycle
  bit [31:0]         after_reset;

  function new(string name = "timer_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    value = uvm_reg_field::type_id::create("value");
    value.configure(this, 32, 0, "RW", counts, after_reset, 1, 1, 1);
  endfunction
endclass

class rv_rt_regs extends uvm_reg_block;
  `uvm_object_utils(rv_rt_regs)

  source_reg source [64];
  timer_reg  mtime [2];
  timer_reg  mtimecmp [2];

  function new(string name = "rv_rt_regs");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    default_map = create_map("default_map", 0, 4, UVM_LITTLE_ENDIAN);

    foreach (source[k])
     begin
      source[k] = source_reg::type_id::create($sformatf("source_%0d", k));
      source[k].configure(this);
      source[k].build();
      default_map.add_reg(source[k], 4 * k, "RW");
     end
    for (int k = 0; k < 2; k++)
     begin
      mtime[k]    = add_timer($sformatf("mtime_%0d", k),    12'h100 + 4 * k, 1, 32'd0);
      mtimecmp[k] = add_timer($sformatf("mtimecmp_%0d", k), 12'h108 + 4 * k, 0, (k == 0) ? 32'hFFFF_FFFF : 32'd0);
     end
    lock_model();
  endfunction

  function timer_reg add_timer(string name, uvm_reg_addr_t address, bit counts, bit [31:0] after_reset);
    timer_reg r = timer_reg::type_id::create(name);

    r.counts      = counts;
    r.after_reset = after_reset;
    r.configure(this);
    r.build();
    default_map.add_reg(r, address, "RW");
    return r;
  endfunction
endclass
