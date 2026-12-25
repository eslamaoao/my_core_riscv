// -----------------------------------------------------------------------------
// File   : rv_rt_seqs.svh
// Owner  : Eslam Ashraf
// Brief  : Sequences: what the world outside does while a program runs
// -----------------------------------------------------------------------------
//   as the page does it     page_bus_seq, page_flash_seq, script_irq_seq, script_bit_error_seq
//   random                  random_bus_seq, random_flash_seq, random_irq_seq, random_bit_error_seq
//   at a chosen moment      moment_irq_seq: waits for a special situation in the pipeline, and
//                           raises an interrupt just then
// -----------------------------------------------------------------------------

// =============================================================================
// Bus and flash
// =============================================================================

// Every memory takes the same time as in the page.
class page_bus_seq extends ahb_answer_seq;
  `uvm_object_utils(page_bus_seq)

  int waits [4] = '{2, 2, 12, 20};     // SRAM, peripherals, flash data, flash word

  function new(string name = "page_bus_seq");
    super.new(name);
  endfunction

  virtual function void choose(ahb_item item);
    item.answer = OKAY;
    case (region_of(item.address))
     REGION_SRAM  : item.waits = waits[0];
     REGION_FLASH : item.waits = waits[2];
     default      : item.waits = waits[1];
    endcase
    if (item.waits > 16) item.answer = DEAD;
    special_devices(item);
  endfunction

  // Two devices always behave in the same way.
  function void special_devices(ahb_item item);
    if ((item.address & ~32'd3) == rv_rt_chip::DEAD_ONE) item.answer = DEAD;
    if ((item.address & ~32'd3) == rv_rt_chip::BROKEN_ONE)
     begin
      item.answer = ERROR;
      item.waits  = 1;
     end
  endfunction
endclass

// Every transfer takes its own time, and some fail.
class random_bus_seq extends page_bus_seq;
  `uvm_object_utils(random_bus_seq)

  int      slowest = 16;               // a smaller number makes a fast bus
  ahb_item last;

  function new(string name = "random_bus_seq");
    super.new(name);
  endfunction

  virtual function void choose(ahb_item item);
    `RANDOMIZE(item)
    if (item.waits > slowest)                       item.waits  = (item.answer == ERROR) ? 1 : slowest;
    if (is_second(item) && (item.answer == DEAD))   item.answer = OKAY;
    special_devices(item);
    last = item;
  endfunction

  // A store of 3 bytes needs two transfers, one right after the other. The core sees them as one
  // access, with one time limit. If only the second one did not answer, the first one would
  // already be in the memory. The page does not know such half accesses.
  function bit is_second(ahb_item item);
    is_second = (last != null) && item.write && last.write && (item.size < 2) && (last.size < 2) &&
                (item.address[31:2] == last.address[31:2]) && (item.cycle == last.cycle + last.waits + 1);
  endfunction
endclass

class page_flash_seq extends flash_answer_seq;
  `uvm_object_utils(page_flash_seq)

  int delay = 20;

  function new(string name = "page_flash_seq");
    super.new(name);
  endfunction

  virtual function void choose(flash_item item);
    foreach (item.delay[k]) item.delay[k] = delay;
  endfunction
endclass

class random_flash_seq extends page_flash_seq;
  `uvm_object_utils(random_flash_seq)

  function new(string name = "random_flash_seq");
    super.new(name);
  endfunction

  virtual function void choose(flash_item item);
    `RANDOMIZE(item)
  endfunction
endclass

// =============================================================================
// Interrupts
// =============================================================================

// The interrupts that are written in the program: "# irq 16 at 90"
class script_irq_seq extends uvm_sequence #(irq_item);
  `uvm_object_utils(script_irq_seq)

  virtual clk_rst_if clk_rst;
  program_event_t    events [$];

  function new(string name = "script_irq_seq");
    super.new(name);
  endfunction

  task body();
    int k = 0;

    while (k < events.size())
     begin
      int cycle = events[k].cycle;

      req        = irq_item::type_id::create("req");
      start_item(req);
      req.lines  = '0;
      req.length = 1;
      while ((k < events.size()) && (events[k].cycle == cycle))
       begin
        if (events[k].what == "irq") req.lines[events[k].a[5:0]] = 1'b1;
        k++;
       end
      req.delay  = (cycle > clk_rst.cycle) ? cycle - clk_rst.cycle : 1;
      if (req.lines == '0) req.delay = 0;
      finish_item(req);
     end
  endtask
endclass

class random_irq_seq extends uvm_sequence #(irq_item);
  `uvm_object_utils(random_irq_seq)

  int longest_pause = 300;

  function new(string name = "random_irq_seq");
    super.new(name);
  endfunction

  task body();
    forever
     begin
      req = irq_item::type_id::create("req");
      start_item(req);
      `RANDOMIZE(req)
      if (req.delay > longest_pause) req.delay = 1 + req.delay % longest_pause;
      finish_item(req);
     end
  endtask
endclass

// Waits for a special situation in the pipeline, and raises an interrupt a few cycles later. An
// interrupt needs about 3 cycles from its line to the pipeline. So with a random delay it hits
// all the cycles around the situation.
class moment_irq_seq extends uvm_sequence #(irq_item);
  `uvm_object_utils(moment_irq_seq)

  rv_rt_vsequencer core;

  function new(string name = "moment_irq_seq");
    super.new(name);
  endfunction

  task body();
    forever
     begin
      core.wait_for(rv_rt_view::SITUATIONS[between(0, rv_rt_view::SITUATIONS.size() - 1)]);
      req = irq_item::type_id::create("req");
      start_item(req);
      `RANDOMIZE(req)
      req.delay = between(0, 6);
      finish_item(req);
      repeat (between(0, 60)) @(core.new_cycle);
     end
  endtask
endclass

// =============================================================================
// Bit errors
// =============================================================================

// The bit errors that are written in the program: "# flip 2 bits of 0x10001000 at 90"
class script_bit_error_seq extends uvm_sequence #(bit_error_item);
  `uvm_object_utils(script_bit_error_seq)

  virtual clk_rst_if clk_rst;
  program_event_t    events [$];

  function new(string name = "script_bit_error_seq");
    super.new(name);
  endfunction

  task body();
    foreach (events[k])
     begin
      if (events[k].what != "flip") continue;
      req         = bit_error_item::type_id::create("req");
      start_item(req);
      req.address = events[k].a;
      req.bits    = events[k].b;
      req.delay   = (events[k].cycle > clk_rst.cycle) ? events[k].cycle - clk_rst.cycle : 1;
      finish_item(req);
     end
  endtask
endclass

// Hits words that the program uses.
class random_bit_error_seq extends uvm_sequence #(bit_error_item);
  `uvm_object_utils(random_bit_error_seq)

  bit [31:0] words [$];                // addresses to choose from
  int        number = 8;               // of hits

  function new(string name = "random_bit_error_seq");
    super.new(name);
  endfunction

  task body();
    repeat (number)
     begin
      if (words.size() == 0) return;
      req       = bit_error_item::type_id::create("req");
      start_item(req);
      req.words = words;
      `RANDOMIZE(req)
      finish_item(req);
     end
  endtask
endclass
