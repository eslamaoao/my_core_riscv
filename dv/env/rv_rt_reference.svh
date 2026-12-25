// -----------------------------------------------------------------------------
// File   : rv_rt_reference.svh
// Owner  : Eslam Ashraf
// Brief  : The reference model: runs the HTML core explorer together with the RTL
// -----------------------------------------------------------------------------
// The page must see the same world as the RTL. So this component collects what the monitors
// have seen in a clock cycle: interrupts, bus answers, flash words and bit errors. Then the
// page does the same cycle, and the result goes to the scoreboard.
//
// Some agents only know at the end of cycle N what they did in it. So the page gets cycle N in
// the middle of cycle N+1.
// -----------------------------------------------------------------------------

`uvm_analysis_imp_decl(_cycle)
`uvm_analysis_imp_decl(_irq)
`uvm_analysis_imp_decl(_bus)
`uvm_analysis_imp_decl(_flash)
`uvm_analysis_imp_decl(_bit_error)

// What the page says about one clock cycle
class page_cycle extends uvm_object;
  `uvm_object_utils(page_cycle)

  longint unsigned value [0:SIGNALS-1];
  longint unsigned care  [0:SIGNALS-1];

  function new(string name = "page_cycle");
    super.new(name);
  endfunction
endclass

class rv_rt_reference extends uvm_component;
  `uvm_component_utils(rv_rt_reference)

  uvm_analysis_imp_cycle     #(probe_cycle, rv_rt_reference)    cycle_in;
  uvm_analysis_imp_irq       #(irq_item, rv_rt_reference)       irq_in;
  uvm_analysis_imp_bus       #(ahb_item, rv_rt_reference)       bus_in;
  uvm_analysis_imp_flash     #(flash_delay, rv_rt_reference)    flash_in;
  uvm_analysis_imp_bit_error #(bit_error_item, rv_rt_reference) bit_error_in;
  uvm_analysis_port          #(page_cycle)                      cycle_out;
  uvm_analysis_port          #(irq_item)                        user_irq;    // from the live view

  rv_rt_env_cfg cfg;
  html_model    page;
  event         program_ended;         // the last, endless loop of the program is reached
  int           cycles_behind = 8;     // 0 in the live view: everybody looks at the same cycle

  // What happened in each cycle, until the page has done it
  model_inputs_t inputs [int];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cycle_in     = new("cycle_in", this);
    irq_in       = new("irq_in", this);
    bus_in       = new("bus_in", this);
    flash_in     = new("flash_in", this);
    bit_error_in = new("bit_error_in", this);
    cycle_out    = new("cycle_out", this);
    user_irq     = new("user_irq", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(rv_rt_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CONFIG", "no cfg")
    page = html_model::type_id::create("page");
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    if (cfg.live) cycles_behind = 0;
    page.live = cfg.live;
    page.start(cfg.model_options, cfg.dut);
  endfunction

  function void final_phase(uvm_phase phase);
    page.stop();
  endfunction

  // Loads a program into the page. The page then waits for the first cycle.
  function core_program load(string what, string source = "");
    inputs.delete();
    load = page.load(what, source);
  endfunction

  // ---------------------------------------------------------------------------
  // Collect what happens
  // ---------------------------------------------------------------------------

  // Nothing has happened in this cycle so far.
  function void need(int cycle);
    model_inputs_t nothing;

    if (inputs.exists(cycle)) return;
    nothing.waits = -1;
    inputs[cycle] = nothing;
  endfunction

  function void write_irq(irq_item item);
    need(item.cycle);
    inputs[item.cycle].irq |= item.lines;
  endfunction

  function void write_bus(ahb_item item);
    need(item.cycle);
    inputs[item.cycle].waits = item.waits;
    inputs[item.cycle].error = (item.answer == ERROR);
  endfunction

  function void write_flash(flash_delay item);
    need(item.cycle);
    inputs[item.cycle].flash_delay = item.delay;
  endfunction

  function void write_bit_error(bit_error_item item);
    need(item.cycle);
    inputs[item.cycle].flip_address = item.address;
    inputs[item.cycle].flip_bits    = item.bits;
  endfunction

  // ---------------------------------------------------------------------------
  // The page does the cycle before "now"
  // ---------------------------------------------------------------------------
  // The page works at the same time as the simulator, some cycles behind it. So nobody has to
  // wait. The results come out in the right order, and the scoreboard keeps the cycles of the
  // RTL until then.

  function void write_cycle(probe_cycle now);
    if (!cfg.compare) return;
    if (now.cycle > 0)
     begin
      page.send(inputs[now.cycle - 1]);
      inputs.delete(now.cycle - 1);
      while (page.open > cycles_behind) take_result();
     end
    need(now.cycle);
    inputs[now.cycle].switches = cfg.chip.switches;
  endfunction

  // The program is over: get the results that are still missing.
  function void catch_up();
    while (page.open > 0) take_result();
  endfunction

  function void take_result();
    page_cycle result = page_cycle::type_id::create("result");

    page.get();
    result.value = page.value;
    result.care  = page.care;
    cycle_out.write(result);
    if (page.ended)         ->program_ended;
    if (page.user_irq != 0) raise_for_the_user();
  endfunction

  function void raise_for_the_user();
    irq_item item = irq_item::type_id::create("item");

    item.lines  = page.user_irq;
    item.length = 2;
    user_irq.write(item);
  endfunction
endclass
