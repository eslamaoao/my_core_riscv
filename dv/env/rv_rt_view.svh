// -----------------------------------------------------------------------------
// File   : rv_rt_view.svh
// Owner  : Eslam Ashraf
// Brief  : Reads a clock cycle of the core in words: "is a divide in EX?", "does it sleep?"
// -----------------------------------------------------------------------------
// The coverage uses it to count situations, and the sequences use it to wait for them.
// -----------------------------------------------------------------------------

class rv_rt_view extends uvm_object;
  `uvm_object_utils(rv_rt_view)

  dut_access  dut;
  probe_cycle now;                     // the clock cycle that we look at

  // Situations that happens() knows, also those of kind_in_ex()
  static words_t SITUATIONS = split({"multiply, divide, slow float, load, store, atomic, CSR, branch or jump, fence, ",
                                     "system, trap, MRET, interrupt, sleep, cache miss, two words, half a store, late answer"});

  local int place [string];            // of the signals in the list

  function new(string name = "rv_rt_view");
    super.new(name);
  endfunction

  // A signal of the list in tb/core/compared_signals.svh
  function logic [63:0] get(string signal);
    if (!place.exists(signal)) place[signal] = dut.index(signal);
    get = now.value[place[signal]];
  endfunction

  function bit is(string signal);
    is = get(signal)[0];
  endfunction

  function string mode();
    mode = is("priv_mode") ? "machine mode" : "user mode";
  endfunction

  function string kind_in_ex();
    ctrl_t c = now.id_ex.ctrl;

    if (!now.id_ex.valid)                                   kind_in_ex = "nothing";
    else if (c.branch || c.jal || c.jalr)                   kind_in_ex = "branch or jump";
    else if (c.md_en && c.md_op[2])                         kind_in_ex = "divide";
    else if (c.md_en)                                       kind_in_ex = "multiply";
    else if (c.fp_en && (c.fp_op inside {FP_DIV, FP_SQRT})) kind_in_ex = "slow float";
    else if (c.fp_en)                                       kind_in_ex = "float";
    else if (c.amo_en)                                      kind_in_ex = "atomic";
    else if (c.mem_read)                                    kind_in_ex = "load";
    else if (c.mem_write)                                   kind_in_ex = "store";
    else if (c.csr_en)                                      kind_in_ex = "CSR";
    else if (c.fence || c.fence_i)                          kind_in_ex = "fence";
    else if (c.ecall || c.ebreak || c.mret || c.wfi)        kind_in_ex = "system";
    else                                                    kind_in_ex = "ALU";
  endfunction

  function bit happens(string situation);
    if (now == null) return 0;
    case (situation)
     "trap"        : happens = is("trap_valid");
     "MRET"        : happens = is("mret_valid");
     "interrupt"   : happens = is("irq_accept");
     "sleep"       : happens = is("core_sleep");
     "cache miss"  : happens = (get("cache_state") == 3);        // REFILL
     "two words"   : happens = (get("lsu_state") == 2);          // REQ2
     "half a store": happens = (get("lsu_state") == 2) && now.id_ex.ctrl.mem_write;
     "late answer" : happens = is("lsu_resp_stall");
     default       : happens = (kind_in_ex() == situation);
    endcase
  endfunction
endclass
