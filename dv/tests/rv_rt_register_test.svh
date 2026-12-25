// -----------------------------------------------------------------------------
// File   : rv_rt_register_test.svh
// Owner  : Eslam Ashraf
// Brief  : Tests every register of the interrupt controller and the timer over APB
// -----------------------------------------------------------------------------

class rv_rt_register_test extends rv_rt_base_test;
  `uvm_component_utils(rv_rt_register_test)

  rv_rt_regs regs;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg.compare       = 0;
    cfg.apb.take_over = 1;

    regs = rv_rt_regs::type_id::create("regs");
    regs.build();
    foreach (regs.mtime[k])            // it counts, so nobody can say what it must be
     begin
      uvm_resource_db #(bit)::set({"REG::", regs.mtime[k].get_full_name()}, "NO_REG_TESTS", 1, this);
     end
  endfunction

  function void connect_phase(uvm_phase phase);
    apb_adapter adapter = apb_adapter::type_id::create("adapter");

    regs.default_map.set_sequencer(env.apb.sequencer, adapter);
    regs.default_map.set_auto_predict(1);
  endfunction

  virtual function void programs();
    todo.push_back("page 0");
  endfunction

  virtual function program_vseq create_run(string what);
    register_vseq run = register_vseq::type_id::create("run");
    run.regs = regs;
    return run;
  endfunction
endclass
