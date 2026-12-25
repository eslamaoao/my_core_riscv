// -----------------------------------------------------------------------------
// File   : rv_rt_env.svh
// Owner  : Eslam Ashraf
// Brief  : The UVM environment of the core
// -----------------------------------------------------------------------------
//                      +-------------------- design --------------------+
//                      |  rv_rt_top: core, ITCM, DTCM, interrupts, timer |
//                      +--^-------^--------^--------^---------^-------+--+
//                         |       |        |        |         |       |
//     agents:            irq     ahb     flash  bit_error    apb    probe
//                         |       |        |        |                 |
//                         +-------+----+---+--------+                 |
//                                      | what happened outside        | what the core did
//                                      v                              |
//                         reference: the HTML core explorer           |
//                                      |                              |
//                                      +---------> scoreboard <-------+
//                                                  coverage   <-------+
//
// The virtual sequencer gives one sequence control over all agents.
// -----------------------------------------------------------------------------

class rv_rt_vsequencer extends uvm_sequencer;
  `uvm_component_utils(rv_rt_vsequencer)

  irq_sequencer       irq;
  ahb_sequencer       bus;
  flash_sequencer     flash;
  bit_error_sequencer bit_error;
  apb_sequencer       apb;

  rv_rt_env_cfg       cfg;
  rv_rt_reference     reference;
  rv_rt_scoreboard    scoreboard;
  rv_rt_coverage      coverage;
  bit_error_driver    bit_errors;

  // What the core does now. A sequence can wait for a certain situation.
  uvm_analysis_imp_cycle #(probe_cycle, rv_rt_vsequencer) cycle_in;
  rv_rt_view          view;
  event               new_cycle;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cycle_in = new("cycle_in", this);
    view     = rv_rt_view::type_id::create("view");
  endfunction

  function void write_cycle(probe_cycle now);
    view.now = now;
    ->new_cycle;
  endfunction

  // Gives up after some cycles, because not every program does everything.
  task wait_for(string situation, int patience = 150);
    do
     begin
      @(new_cycle);
      patience--;
     end
    while (!view.happens(situation) && (patience > 0));
  endtask
endclass

class rv_rt_env extends uvm_env;
  `uvm_component_utils(rv_rt_env)

  rv_rt_env_cfg    cfg;

  irq_agent        irq;
  ahb_agent        ahb;
  flash_agent      flash;
  bit_error_agent  bit_error;
  apb_agent        apb;
  probe_monitor    probe;

  rv_rt_reference  reference;
  rv_rt_scoreboard scoreboard;
  rv_rt_coverage   coverage;
  rv_rt_vsequencer vsequencer;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(rv_rt_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CONFIG", "no cfg")
    uvm_config_db #(rv_rt_env_cfg)::set(this, "*", "cfg", cfg);
    uvm_config_db #(ahb_memory)::set(this, "*", "memory", cfg.chip);
    uvm_config_db #(dut_access)::set(this, "*", "dut", cfg.dut);
    uvm_config_db #(virtual clk_rst_if)::set(this, "*", "clk_rst", cfg.clk_rst);

    irq        = irq_agent::type_id::create("irq", this);
    ahb        = ahb_agent::type_id::create("ahb", this);
    flash      = flash_agent::type_id::create("flash", this);
    bit_error  = bit_error_agent::type_id::create("bit_error", this);
    apb        = apb_agent::type_id::create("apb", this);
    probe      = probe_monitor::type_id::create("probe", this);
    reference  = rv_rt_reference::type_id::create("reference", this);
    scoreboard = rv_rt_scoreboard::type_id::create("scoreboard", this);
    coverage   = rv_rt_coverage::type_id::create("coverage", this);
    vsequencer = rv_rt_vsequencer::type_id::create("vsequencer", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    probe.clk_rst        = cfg.clk_rst;
    probe.dut            = cfg.dut;
    scoreboard.reference = reference;

    // What the RTL does
    probe.cycles.connect(scoreboard.rtl_in);
    ahb.monitor.transfers.connect(scoreboard.transfer_in);
    bit_error.driver.done.connect(scoreboard.bit_error_in);
    probe.cycles.connect(coverage.cycle_in);
    probe.cycles.connect(vsequencer.cycle_in);
    ahb.monitor.transfers.connect(coverage.transfer_in);

    // What the page needs to do the same
    probe.cycles.connect(reference.cycle_in);
    irq.monitor.raised.connect(reference.irq_in);
    ahb.driver.answers.connect(reference.bus_in);
    flash.driver.delays.connect(reference.flash_in);
    bit_error.driver.done.connect(reference.bit_error_in);

    // What the page does, and what somebody does in the live view
    reference.cycle_out.connect(scoreboard.page_in);
    reference.user_irq.connect(irq.driver.extra);

    vsequencer.irq        = irq.sequencer;
    vsequencer.bus        = ahb.sequencer;
    vsequencer.flash      = flash.sequencer;
    vsequencer.bit_error  = bit_error.sequencer;
    vsequencer.apb        = apb.sequencer;
    vsequencer.cfg        = cfg;
    vsequencer.view.dut   = cfg.dut;
    vsequencer.reference  = reference;
    vsequencer.scoreboard = scoreboard;
    vsequencer.coverage   = coverage;
    vsequencer.bit_errors = bit_error.driver;
  endfunction
endclass
