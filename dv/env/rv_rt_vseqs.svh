// -----------------------------------------------------------------------------
// File   : rv_rt_vseqs.svh
// Owner  : Eslam Ashraf
// Brief  : Virtual sequences: load a program, run it, check the end
// -----------------------------------------------------------------------------
// program_vseq is the base of all tests. It does the same steps for every program:
//
//   1. reset the core, load the program into the RTL and into the page
//   2. start the sequences that play the world outside
//   3. wait until the program has ended, or until the scoreboard has found a difference
//   4. compare registers and memory
//
// A test changes the functions that choose the sequences in step 2.
// -----------------------------------------------------------------------------

class program_vseq extends uvm_sequence;
  `uvm_object_utils(program_vseq)
  `uvm_declare_p_sequencer(rv_rt_vsequencer)

  string       what;                   // "page 3", "file my.s", "random 17" or "pieces 5"
  int          max_cycles = 4000;

  core_program code;

  function new(string name = "program_vseq");
    super.new(name);
  endfunction

  task body();
    prepare();
    p_sequencer.cfg.clk_rst.end_reset();
    fork
     begin : world
      fork
        run_bus();
        run_flash();
        run_interrupts();
        run_bit_errors();
        run_switches();
      join
     end
     wait_for_end();
    join_any
    stop_sequences();
    disable fork;
    p_sequencer.reference.catch_up();
    if (p_sequencer.reference.page.ended) p_sequencer.scoreboard.check_end();
    p_sequencer.coverage.reset_comes();
    p_sequencer.cfg.clk_rst.start_reset();
  endtask

  // ---------------------------------------------------------------------------
  // Step 1
  // ---------------------------------------------------------------------------

  task prepare();
    rv_rt_env_cfg cfg = p_sequencer.cfg;

    cfg.clk_rst.start_reset();
    code = p_sequencer.reference.load(what, make_source());
    p_sequencer.scoreboard.start_program(code.title);
    p_sequencer.bit_errors.forget();
    `uvm_info("PROGRAM", code.title, UVM_LOW)

    // Memory starts with zeros, except for the program.
    cfg.dut.clear_memories();
    cfg.chip.clear();
    foreach (code.memory[address])
     begin
      if (region_of(address) inside {REGION_ROM, REGION_ITCM, REGION_DTCM}) cfg.dut.write_word(address, code.memory[address]);
      else                                                                  cfg.chip.words[address] = code.memory[address];
     end

    @(posedge cfg.clk_rst.clk);
    cfg.dut.start_at(code.boot_address, code.trap_address);
    fork
     begin
      // Start values of registers. They must be there when the reset has ended.
      @(posedge cfg.clk_rst.rst_n);
      for (int r = 1; r < 32; r++) cfg.dut.write_register(r, code.registers[r]);
      cfg.dut.write_csrs(code.csrs);
      foreach (code.interrupts[number]) cfg.dut.write_interrupt_settings(number, code.interrupts[number]);
     end
    join_none
  endtask

  // "pieces" is a program that UVM makes itself, see rv_rt_program.svh. The page has the others.
  function string make_source();
    random_program program_text = random_program::type_id::create("program_text");

    if ((what.len() < 6) || (what.substr(0, 5) != "pieces")) return "";
    program_text.length = between(60, 140);
    return program_text.text();
  endfunction

  // ---------------------------------------------------------------------------
  // Step 2: the world outside. This is how the page does it.
  // ---------------------------------------------------------------------------

  virtual task run_bus();
    page_bus_seq seq = page_bus_seq::type_id::create("bus_seq");
    seq.waits = code.waits;
    seq.start(p_sequencer.bus, this);
  endtask

  virtual task run_flash();
    page_flash_seq seq = page_flash_seq::type_id::create("flash_seq");
    seq.delay = code.waits[3];
    seq.start(p_sequencer.flash, this);
  endtask

  virtual task run_interrupts();
    script_irq_seq seq = script_irq_seq::type_id::create("irq_seq");
    seq.clk_rst = p_sequencer.cfg.clk_rst;
    seq.events  = code.events;
    seq.start(p_sequencer.irq, this);
  endtask

  virtual task run_bit_errors();
    script_bit_error_seq seq = script_bit_error_seq::type_id::create("bit_error_seq");
    seq.clk_rst = p_sequencer.cfg.clk_rst;
    seq.events  = code.events;
    seq.start(p_sequencer.bit_error, this);
  endtask

  // The switches can only change just after a clock edge.
  task run_switches();
    virtual clk_rst_if clk_rst = p_sequencer.cfg.clk_rst;

    foreach (code.events[k])
     begin
      if (code.events[k].what != "switches") continue;
      while (clk_rst.cycle < code.events[k].cycle) @(posedge clk_rst.clk) #1;
      p_sequencer.cfg.chip.switches = code.events[k].a;
     end
  endtask

  // ---------------------------------------------------------------------------
  // Steps 3 and 4
  // ---------------------------------------------------------------------------

  virtual task wait_for_end();
    fork
      wait_for_last_loop();
      @(p_sequencer.scoreboard.difference);
      repeat (max_cycles) @(posedge p_sequencer.cfg.clk_rst.clk);
    join_any
    disable fork;
  endtask

  // The program ends with "done: j done". An interrupt can still come after that. So nothing new
  // may happen from then on, and the core must stay in this loop for some time.
  task wait_for_last_loop();
    int quiet = 0;

    @(p_sequencer.reference.program_ended);
    p_sequencer.irq.stop_sequences();
    p_sequencer.bit_error.stop_sequences();
    while (quiet < 20)
     begin
      @(posedge p_sequencer.cfg.clk_rst.clk);
      quiet = p_sequencer.reference.page.ended ? quiet + 1 : 0;
     end
  endtask

  function void stop_sequences();
    p_sequencer.irq.stop_sequences();
    p_sequencer.bus.stop_sequences();
    p_sequencer.flash.stop_sequences();
    p_sequencer.bit_error.stop_sequences();
  endfunction
endclass

// =============================================================================
// The same programs in a wild world
// =============================================================================
// Every transfer takes its own time, and some fail. Interrupts come at any time, half of them
// in a special situation. In some programs bits of the memories turn around.

class random_vseq extends program_vseq;
  `uvm_object_utils(random_vseq)

  int with_bit_errors = 30;            // percent of the programs

  function new(string name = "random_vseq");
    super.new(name);
  endfunction

  virtual task run_bus();
    random_bus_seq seq = random_bus_seq::type_id::create("bus_seq");
    case (between(0, 3))
     0       : seq.slowest = 0;
     1       : seq.slowest = 3;
     default : seq.slowest = 16;
    endcase
    seq.start(p_sequencer.bus, this);
  endtask

  virtual task run_flash();
    random_flash_seq seq = random_flash_seq::type_id::create("flash_seq");
    seq.start(p_sequencer.flash, this);
  endtask

  virtual task run_interrupts();
    if (chance(50))
     begin
      random_irq_seq seq = random_irq_seq::type_id::create("irq_seq");
      seq.start(p_sequencer.irq, this);
     end
    else
     begin
      moment_irq_seq seq = moment_irq_seq::type_id::create("irq_seq");
      seq.core = p_sequencer;
      seq.start(p_sequencer.irq, this);
     end
  endtask

  virtual task run_bit_errors();
    random_bit_error_seq seq = random_bit_error_seq::type_id::create("bit_error_seq");

    if (!chance(with_bit_errors)) return;
    foreach (code.memory[address]) if (may_break(address)) seq.words.push_back(address);
    seq.start(p_sequencer.bit_error, this);
  endtask

  // Data, and the middle of the code. Not the start and not the trap handler: a program can not
  // go on without them.
  virtual function bit may_break(bit [31:0] address);
    may_break = address inside {[DTCM_BASE + 32'h40     : DTCM_BASE + 32'h9F],
                                [ITCM_BASE + 32'h1C000  : ITCM_BASE + 32'h1C05F],
                                [ITCM_BASE + 32'h100    : ITCM_BASE + 32'h1BF]};
  endfunction
endclass

// =============================================================================
// A reset in the middle of a program
// =============================================================================
// The next program starts with this reset. If anything is left over, it goes wrong at once.
// The reset comes just when a certain thing happens in the core, for example a divide.

class reset_vseq extends random_vseq;
  `uvm_object_utils(reset_vseq)

  string situation;                    // see SITUATIONS in rv_rt_view.svh

  function new(string name = "reset_vseq");
    super.new(name);
  endfunction

  virtual task wait_for_end();
    fork
      super.wait_for_end();
      wait_for_a_good_moment();
    join_any
    disable fork;
    #(between(1, 9));                  // also in the middle of a clock cycle
  endtask

  task wait_for_a_good_moment();
    repeat (between(0, 30)) @(posedge p_sequencer.cfg.clk_rst.clk);
    p_sequencer.wait_for(situation, 1000);
  endtask
endclass

// =============================================================================
// Registers of the interrupt controller and the timer
// =============================================================================
// The APB agent takes the place of the core. The core runs a small program in the meantime, and
// nobody compares it with the page.

class register_vseq extends program_vseq;
  `uvm_object_utils(register_vseq)

  rv_rt_regs regs;

  function new(string name = "register_vseq");
    super.new(name);
    what = "page 0";
  endfunction

  virtual task wait_for_end();
    check_reset_values();
    check_every_register();
    check_every_bit();
    check_bytes();
    check_software_interrupt();
  endtask

  // Every register has its reset value.
  task check_reset_values();
    uvm_reg_hw_reset_seq seq = uvm_reg_hw_reset_seq::type_id::create("seq");
    seq.model = regs;
    seq.start(null, this);
  endtask

  // Every register keeps its own value: write all of them first, then read all of them.
  task check_every_register();
    uvm_status_e   status;
    uvm_reg_data_t value;

    repeat (2)
     begin
      foreach (regs.source[k])   regs.source[k].write(status, $urandom(), .parent(this));
      foreach (regs.mtimecmp[k]) regs.mtimecmp[k].write(status, $urandom(), .parent(this));
      foreach (regs.source[k])   regs.source[k].mirror(status, UVM_CHECK, .parent(this));
      foreach (regs.mtimecmp[k]) regs.mtimecmp[k].mirror(status, UVM_CHECK, .parent(this));
     end
  endtask

  // Every bit alone, for a few registers. All of them would take too long.
  task check_every_bit();
    uvm_reg_single_bit_bash_seq seq = uvm_reg_single_bit_bash_seq::type_id::create("seq");
    uvm_reg                     some [$];

    some.push_back(regs.source[0]);
    some.push_back(regs.source[16]);
    some.push_back(regs.source[63]);
    some.push_back(regs.mtimecmp[0]);
    foreach (some[k])
     begin
      seq.rg = some[k];
      seq.start(null, this);
     end
  endtask

  // A write of one byte leaves the other three alone.
  task check_bytes();
    bit [31:0] all  = 32'h8803_0100;             // level, edge and shv, ie
    bit [31:0] data;

    for (int k = 0; k < 4; k++)
     begin
      access(9'h050, 1, 4'b1111, all);
      data = '0;
      access(9'h050, 1, 4'b0001 << k, data);
      access(9'h050, 0, 4'b0000, data);
      expect_value("one byte", data, all & ~(32'hFF << (8 * k)));
     end
  endtask

  // Software sets and clears the waiting bit of an edge-triggered source.
  task check_software_interrupt();
    bit [31:0] data;

    data = 32'h0002_0001;
    access(9'h054, 1, 4'b1111, data);
    access(9'h054, 0, 4'b0000, data);
    expect_value("software sets the interrupt", data, 32'h0002_0001);
    data = 32'h0002_0000;
    access(9'h054, 1, 4'b1111, data);
    access(9'h054, 0, 4'b0000, data);
    expect_value("software clears the interrupt", data, 32'h0002_0000);
  endtask

  task access(bit [8:0] address, bit write, bit [3:0] bytes, ref bit [31:0] data);
    apb_item item;

    `uvm_create_on(item, p_sequencer.apb)
    start_item(item, -1, p_sequencer.apb);
    item.address = address;
    item.write   = write;
    item.bytes   = bytes;
    item.data    = data;
    finish_item(item);
    data = item.data;
  endtask

  function void expect_value(string what, bit [31:0] is, bit [31:0] must_be);
    if (is != must_be) `uvm_error("REGISTER", $sformatf("%s: %h, must be %h", what, is, must_be))
  endfunction
endclass
