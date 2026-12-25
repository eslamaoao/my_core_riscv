// -----------------------------------------------------------------------------
// File   : rv_rt_base_test.svh
// Owner  : Eslam Ashraf
// Brief  : What all tests have in common, and the tests that run ready-made programs
// -----------------------------------------------------------------------------
// A test is a list of programs, and the kind of world in which they run:
//
//   programs()    fills the list "todo", for example "page 3" or "random 17"
//   create_run()  makes the virtual sequence that runs one of them
//
// So a new test is a class with two short functions.
//
// Options for the command line:
//
//   +count=<n>        number of programs
//   +first=<n>        number of the first one
//   +max_cycles=<n>   a program that does not end is stopped after this many clock cycles
//   +live=<port>      show the simulation in the browser, see dv/live
//   +stop             stop at the first difference
// -----------------------------------------------------------------------------

class rv_rt_base_test extends uvm_test;
  `uvm_component_utils(rv_rt_base_test)

  rv_rt_env     env;
  rv_rt_env_cfg cfg;

  string        todo [$];
  int           count      = 10;
  int           first      = 1;
  int           max_cycles = 4000;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(rv_rt_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CONFIG", "the testbench top gives no cfg")
    uvm_config_db #(rv_rt_env_cfg)::set(this, "env", "cfg", cfg);
    void'($value$plusargs("count=%d", count));
    void'($value$plusargs("first=%d", first));
    void'($value$plusargs("max_cycles=%d", max_cycles));
    env = rv_rt_env::type_id::create("env", this);
  endfunction

  // UVM knows this option by itself, but not when it is compiled without its C part.
  function void end_of_elaboration_phase(uvm_phase phase);
    string verbosity;

    if (!$value$plusargs("UVM_VERBOSITY=%s", verbosity)) return;
    case (verbosity)
     "UVM_LOW"   : uvm_top.set_report_verbosity_level_hier(UVM_LOW);
     "UVM_HIGH"  : uvm_top.set_report_verbosity_level_hier(UVM_HIGH);
     "UVM_DEBUG" : uvm_top.set_report_verbosity_level_hier(UVM_DEBUG);
     default     : uvm_top.set_report_verbosity_level_hier(UVM_MEDIUM);
    endcase
  endfunction

  virtual function void programs();
  endfunction

  virtual function program_vseq create_run(string what);
    program_vseq run = program_vseq::type_id::create("run");
    return run;
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    env.reference.page.say({"test ", get_type_name()});
    programs();
    foreach (todo[k])
     begin
      program_vseq run = create_run(todo[k]);
      run.what       = todo[k];
      run.max_cycles = max_cycles;
      run.start(env.vsequencer);
      if ($test$plusargs("stop") && (env.scoreboard.bad_programs > 0)) break;
     end
    phase.drop_objection(this);
  endtask

  // The last line of the log says it clearly.
  function void report_phase(uvm_phase phase);
    uvm_report_server server = uvm_report_server::get_server();
    int               bad    = server.get_severity_count(UVM_ERROR) + server.get_severity_count(UVM_FATAL);

    `uvm_info("RESULT", (bad == 0) ? "TEST PASSED" : $sformatf("TEST FAILED, %0d errors", bad), UVM_NONE)
  endfunction
endclass

// The programs of the page, with everything that happens in them
class rv_rt_page_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_page_test)

  // Some of these programs never end. After 600 cycles nothing new happens in them.
  function new(string name, uvm_component parent);
    super.new(name, parent);
    first      = 0;
    count      = 26;
    max_cycles = 600;
  endfunction

  virtual function void programs();
    for (int n = first; n < first + count; n++) todo.push_back($sformatf("page %0d", n));
  endfunction
endclass

// The programs whose files are in a list, one name in every line: +list=<file>. With +wild they
// run in a random world.
class rv_rt_file_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_file_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    max_cycles = 20000;
  endfunction

  virtual function void programs();
    string list, name;
    int    file;

    if (!$value$plusargs("list=%s", list)) `uvm_fatal("TEST", "this test needs +list=<file>")
    file = $fopen(list, "r");
    if (file == 0) `uvm_fatal("TEST", {"cannot read ", list})
    while ($fscanf(file, "%s", name) == 1) todo.push_back({"file ", name});
    $fclose(file);
  endfunction

  virtual function program_vseq create_run(string what);
    random_vseq run = random_vseq::type_id::create("run");

    if ($test$plusargs("wild")) return run;
    return super.create_run(what);
  endfunction
endclass
