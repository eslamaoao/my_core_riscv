// -----------------------------------------------------------------------------
// File   : rv_rt_random_tests.svh
// Owner  : Eslam Ashraf
// Brief  : Tests with random programs in a random world
// -----------------------------------------------------------------------------
//   rv_rt_random_test    programs with a bit of everything (tb/core/random_programs.js)
//   rv_rt_hazard_test    programs made by UVM, with as many dependencies as possible
//   rv_rt_reset_test     both, but a reset comes in the middle
//
// The program is chosen by its number (+first), and the world by the seed of the simulator. So
// the same two numbers always give the same test again.
// -----------------------------------------------------------------------------

class rv_rt_random_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_random_test)

  // Every third random program never ends, for example because it sleeps with its interrupts
  // switched off. The others need less than this.
  function new(string name, uvm_component parent);
    super.new(name, parent);
    max_cycles = 1600;
  endfunction

  virtual function void programs();
    for (int n = first; n < first + count; n++) todo.push_back($sformatf("random %0d", n));
  endfunction

  virtual function program_vseq create_run(string what);
    random_vseq run = random_vseq::type_id::create("run");
    return run;
  endfunction
endclass

// A reset in each of the situations in rv_rt_view.svh, one after the other
class rv_rt_reset_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_reset_test)

  int number = 0;                      // of the next program

  function new(string name, uvm_component parent);
    super.new(name, parent);
    count = rv_rt_view::SITUATIONS.size();
  endfunction

  function string situation(int n);
    situation = rv_rt_view::SITUATIONS[n % rv_rt_view::SITUATIONS.size()];
  endfunction

  // Which kind of program gets there soon?
  virtual function void programs();
    for (int n = 0; n < count; n++)
     begin
      case (situation(n))
       "sleep"                                        : todo.push_back("page 24");
       "fence", "system", "trap", "MRET", "interrupt" : todo.push_back($sformatf("random %0d", first + n));
       default                                        : todo.push_back($sformatf("pieces %0d", first + n));
      endcase
     end
  endfunction

  virtual function program_vseq create_run(string what);
    reset_vseq run = reset_vseq::type_id::create("run");
    run.situation = situation(number);
    number++;
    return run;
  endfunction
endclass

class rv_rt_hazard_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_hazard_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    max_cycles = 1600;
  endfunction

  virtual function void programs();
    for (int n = first; n < first + count; n++) todo.push_back($sformatf("pieces %0d", n));
  endfunction

  virtual function program_vseq create_run(string what);
    random_vseq run = random_vseq::type_id::create("run");
    return run;
  endfunction
endclass
