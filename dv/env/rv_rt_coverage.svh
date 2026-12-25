// -----------------------------------------------------------------------------
// File   : rv_rt_coverage.svh
// Owner  : Eslam Ashraf
// Brief  : Coverage: which situations did the tests really reach?
// -----------------------------------------------------------------------------
// The scoreboard says whether the core is right. The coverage says how much we have tried.
// dv/testplan.md explains every question, and which test is made for it.
//
// Most questions need to know which instruction is in which stage. The records between the
// stages do not have its bits any more. So this class moves them along, exactly like the
// pipeline does.
// -----------------------------------------------------------------------------

class rv_rt_coverage extends uvm_component;
  `uvm_component_utils(rv_rt_coverage)

  uvm_analysis_imp_cycle    #(probe_cycle, rv_rt_coverage) cycle_in;
  uvm_analysis_imp_transfer #(ahb_item, rv_rt_coverage)    transfer_in;

  rv_rt_env_cfg cfg;
  cover_plan    plan;

  cover_point   instructions, short_instructions, forwarding, waiting, branches;
  cover_point   exceptions, killed_by_trap, stopped_by_irq, interrupts, modes;
  cover_point   memories, refused, positions, atomics, bus, cache, bit_errors;
  cover_point   protection, regions, csrs, rounding, float_flags;
  cover_point   ctrl_steps, lsu_steps, cache_steps, resets;

  // The instruction in a stage
  typedef struct
  {
    bit          valid;
    int          row;                  // in the official table (riscv_opcodes_pkg)
    logic [31:0] bits;                 // its 32-bit form
    logic [15:0] half;                 // its 16-bit form, if it has one
    bit          is_short;
  } instr_t;

  localparam instr_t NOTHING = '{valid: 0, row: -1, bits: 0, half: 0, is_short: 0};

  instr_t       in_ex, in_mem, in_wb;

  rv_rt_view    view;
  probe_cycle   now;
  probe_cycle   last;
  bit           data_from_itcm;        // the last access to the ITCM came from the data port
  bit           jumped;                // the last instruction that left EX was a taken branch

  // Names of the states, in the order of their codes
  words_t       ctrl_names  = split("RUN, REDIRECT, IRQ_DRAIN, SLEEP");
  words_t       lsu_names   = split("IDLE, REQ1, REQ2, AMO_WR");
  words_t       cache_names = split("IDLE, LOOKUP, REFILL_REQ, REFILL, RESPOND");

  localparam string KINDS  = {"nothing, ALU, multiply, divide, float, slow float, ",
                              "load, store, atomic, CSR, branch or jump, fence, system"};
  localparam string PLACES = "boot ROM, ITCM, DTCM, SRAM, device, flash";

  // The rules of the load/store unit, in the order of the bits in lsu_split.sv
  words_t       rules = split({"no memory at this address, ",
                               "second word has no memory, ",
                               "two words in different memories, ",
                               "device needs an aligned access, ",
                               "store to a read-only memory, ",
                               "atomic in the wrong memory, ",
                               "memory protection for the first word, ",
                               "memory protection for the second word"});

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cycle_in    = new("cycle_in", this);
    transfer_in = new("transfer_in", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(rv_rt_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CONFIG", "no cfg")
    view     = rv_rt_view::type_id::create("view");
    view.dut = cfg.dut;
    make_plan();
  endfunction

  // ===========================================================================
  // 1. The questions
  // ===========================================================================

  function void make_plan();
    csr_addr_e csr;

    plan = new;

    // Instructions
    instructions = plan.point("Instructions", "Did every instruction finish at least once?");
    foreach (OPCODES[k]) instructions.add_one(name_of(k));

    short_instructions = plan.point("16-bit instructions", "Did every 16-bit form finish at least once?");
    short_instructions.add("c.addi4spn, c.lw, c.sw, c.nop, c.addi, c.jal, c.li, c.addi16sp, c.lui");
    short_instructions.add("c.srli, c.srai, c.andi, c.sub, c.xor, c.or, c.and, c.j, c.beqz, c.bnez");
    short_instructions.add("c.slli, c.lwsp, c.jr, c.mv, c.ebreak, c.jalr, c.add, c.swsp");

    branches = plan.point("Branches", "Was every branch taken and not taken?");
    branches.pairs("beq, bne, blt, bge, bltu, bgeu", "taken, not taken");
    branches.add("jump to the middle of a word, taken branch right after a taken branch");

    // Pipeline
    forwarding = plan.point("Forwarding", "Did every operand come from every place?");
    forwarding.pairs("rs1, rs2, rs3", "from EX, from MEM, from WB, from the register file");

    waiting = plan.point("Reasons to wait", "Did the pipeline wait for every reason, also for two at a time?");
    waiting.add("load-use, status CSR, divide, slow float, memory is busy, answer is late, no instruction yet");
    waiting.add("load-use and answer is late, status CSR and answer is late, divide and answer is late");
    waiting.add("slow float and answer is late, memory is busy and answer is late");
    waiting.never("memory is busy and answer is late", "an access only starts when the answer before it is there");

    // Traps
    exceptions = plan.point("Exceptions", "Did every exception happen, in both modes?");
    exceptions.pairs({"instruction access fault, illegal instruction, breakpoint, load misaligned, ",
                      "load access fault, store misaligned, store access fault, environment call"},
                     "user mode, machine mode");
    exceptions.add("address of a handler can not be read");

    killed_by_trap = plan.point("Thrown away by a trap", "What was in EX when an older instruction trapped?");
    killed_by_trap.add(KINDS);

    stopped_by_irq = plan.point("Interrupted", "What was in EX when an interrupt was accepted?");
    stopped_by_irq.add(KINDS);

    interrupts = plan.point("Interrupts", "Did interrupts come in every way?");
    interrupts.add("in user mode, in machine mode, inside another handler, while the core sleeps");
    interrupts.add("own handler, common handler, from the timer, from outside");
    interrupts.add("an older exception comes first, core wakes up without a handler");
    interrupts.add("mnxti finds the next one, mnxti finds nothing");

    modes = plan.point("Changes of the mode", "Did the core change between the modes in every way?");
    modes.add("user to machine by an exception, user to machine by an interrupt");
    modes.add("machine to user by MRET, machine to machine by MRET");

    // Memory
    memories = plan.point("Memories", "Was every memory used in every way?");
    memories.pairs(PLACES, "load, store, atomic");
    memories.never("boot ROM / store",  "refused before it reaches a memory");
    memories.never("boot ROM / atomic", "refused before it reaches a memory");
    memories.never("ITCM / atomic",     "refused before it reaches a memory");
    memories.never("device / atomic",   "refused before it reaches a memory");
    memories.never("flash / store",     "refused before it reaches a memory");
    memories.never("flash / atomic",    "refused before it reaches a memory");

    refused = plan.point("Refused accesses", "Was every rule of the load/store unit broken?");
    foreach (rules[k]) refused.add_one(rules[k]);
    refused.add_one("misaligned atomic");

    positions = plan.point("Position in the word", "Did every access start at every byte of a word?");
    positions.pairs("lb, lbu, lh, lhu, lw, sb, sh, sw", "byte 0, byte 1, byte 2, byte 3");

    atomics = plan.point("Atomics", "Did SC succeed and fail?");
    atomics.add("SC writes, SC without a reservation, SC directly behind its LR, reservation lost in a trap");

    bus = plan.point("Bus", "Did the devices answer at every speed, and with errors?");
    bus.pairs("0 waits, 1 wait, 2 to 3 waits, 4 to 7 waits, 8 to 15 waits, 16 waits, never", "read, write");
    bus.pairs("error", "read, write");
    bus.add("write of a byte, write of a half-word, write of a word, locked, in user mode, in machine mode");

    cache = plan.point("Instruction cache", "What did the cache do?");
    cache.add("hit, miss, jump away while a line is coming, FENCE.I while a line is coming");

    bit_errors = plan.point("Wrong bits in the memories", "Were bit errors seen everywhere?");
    bit_errors.pairs("ITCM fetch, ITCM data, DTCM data", "1 bit repaired, 2 bits found");

    // Protection and CSRs
    protection = plan.point("Memory protection", "Was every kind of access refused, in both modes?");
    protection.pairs("fetch, load, store", "user mode, machine mode");

    regions = plan.point("Protection regions", "Was every kind of region used?");
    regions.pairs("from-to (TOR), 4 bytes (NA4), 2^n bytes (NAPOT)", "for user mode, locked for both modes");

    csrs = plan.point("CSRs", "Was every CSR read and written?");
    csr = csr.first();
    forever
     begin
      csrs.pairs(csr_name(csr), "read, write");
      if (csr[11:10] == 2'b11) csrs.never({csr_name(csr), " / write"}, "read-only, so a write is an illegal instruction");
      if (csr == csr.last()) break;
      csr = csr.next();
     end

    // Floating point
    rounding = plan.point("Rounding", "Was every operation rounded in every mode?");
    rounding.pairs("add or subtract, multiply, divide, square root, multiply and add, float to integer, integer to float",
                   "nearest even, to zero, down, up, nearest away");

    float_flags = plan.point("Float flags", "Was every flag set?");
    float_flags.add("invalid, divide by zero, overflow, underflow, inexact");

    // State machines
    ctrl_steps = plan.point("Pipeline controller", "Did it take every step of its state machine?");
    ctrl_steps.add("RUN to REDIRECT, RUN to IRQ_DRAIN, RUN to SLEEP, REDIRECT to RUN");
    ctrl_steps.add("IRQ_DRAIN to REDIRECT, SLEEP to IRQ_DRAIN, SLEEP to REDIRECT");

    lsu_steps = plan.point("Load/store unit", "Did it take every step of its state machine?");
    lsu_steps.add("IDLE to REQ1, IDLE to REQ2, IDLE to AMO_WR, REQ1 to IDLE");
    lsu_steps.add("REQ1 to REQ2, REQ1 to AMO_WR, REQ2 to IDLE, AMO_WR to IDLE");
    lsu_steps.never("REQ1 to AMO_WR", "an atomic only starts when nothing is open, and then its read is taken at once");

    cache_steps = plan.point("Cache controller", "Did it take every step of its state machine?");
    cache_steps.add("IDLE to LOOKUP, LOOKUP to IDLE, LOOKUP to REFILL_REQ");
    cache_steps.add("REFILL_REQ to REFILL, REFILL to RESPOND, RESPOND to IDLE");

    resets = plan.point("Reset in the middle", "What was going on when the reset came?");
    resets.add("a divide, a slow float, an open access to a memory, a cache line on its way");
    resets.add("the core sleeps, an interrupt is accepted, a store over two words");
  endfunction

  // ===========================================================================
  // 2. Look at one clock cycle
  // ===========================================================================

  // Short names for what the view knows
  function logic [63:0] get(string signal);
    get = view.get(signal);
  endfunction

  function bit is(string signal);
    is = view.is(signal);
  endfunction

  function string mode();
    mode = view.mode();
  endfunction

  function void write_cycle(probe_cycle now);
    this.now = now;
    view.now = now;
    if (now.cycle == 0)                // a new program
     begin
      in_ex  = NOTHING;
      in_mem = NOTHING;
      in_wb  = NOTHING;
      last   = null;
     end

    look_at_id();
    look_at_ex();
    look_at_memory();
    look_at_wb();
    look_at_traps();
    if (last != null) look_at_steps();

    move_along();
    last = now;
  endfunction

  // The pipeline goes on: the same rules as in the core
  function void move_along();
    if (is("mem_wb_bubble")) in_wb = NOTHING;
    else                     in_wb = in_mem;

    if (is("ex_mem_bubble"))    in_mem = NOTHING;
    else if (!is("ex_mem_hold")) in_mem = in_ex;

    if (is("id_ex_bubble"))     in_ex = NOTHING;
    else if (!is("id_ex_hold"))  in_ex = instr_in_id();
  endfunction

  function instr_t instr_in_id();
    instr_in_id          = NOTHING;
    instr_in_id.valid    = now.if_id.valid;
    instr_in_id.bits     = now.if_id.instr;
    instr_in_id.half     = now.if_id.instr_orig[15:0];
    instr_in_id.is_short = now.if_id.is_compressed;
    instr_in_id.row      = (now.if_id.valid && !now.if_id.fetch_fault && !now.if_id.illegal_c) ? find_row(now.if_id.instr) : -1;
  endfunction

  // ---------------------------------------------------------------------------
  // ID: operands, waiting
  // ---------------------------------------------------------------------------

  function void look_at_id();
    instr_t x = instr_in_id();

    if (is("id_stall") && !is("ex_busy"))            waiting.hit("load-use");
    if (is("id_halt"))                               waiting.hit("status CSR");
    if (!is("instr_valid") && !is("core_sleep"))     waiting.hit("no instruction yet");

    if (x.valid && (x.row >= 0) && !is("id_ex_hold") && !is("id_ex_bubble"))
     begin
      if (OPCODES[x.row].rs1) forwarding.hit2("rs1", source(now.forwarded[0]));
      if (OPCODES[x.row].rs2) forwarding.hit2("rs2", source(now.forwarded[1]));
      if (OPCODES[x.row].rs3) forwarding.hit2("rs3", source(now.forwarded[2]));
     end
    if (now.if_id.valid && now.if_id.fetch_fault && (now.if_id.fault_cause == if_pkg::FLT_PMP)) protection.hit2("fetch", mode());
  endfunction

  function string source(logic [2:0] hit);       // from EX, MEM, WB
    if (hit[2])      source = "from EX";
    else if (hit[1]) source = "from MEM";
    else if (hit[0]) source = "from WB";
    else             source = "from the register file";
  endfunction

  // ---------------------------------------------------------------------------
  // EX: branches, waiting, rounding
  // ---------------------------------------------------------------------------

  function void look_at_ex();
    bit late = is("lsu_resp_stall");

    if (is("ex_busy") &&  now.id_ex.ctrl.md_en)      waiting.hit("divide");
    if (is("ex_busy") && !now.id_ex.ctrl.md_en)      waiting.hit("slow float");
    if (is("lsu_req_stall"))                         waiting.hit("memory is busy");
    if (late)
     begin
      waiting.hit("answer is late");
      if (is("id_stall") && !is("ex_busy"))          waiting.hit("load-use and answer is late");
      if (is("id_halt"))                             waiting.hit("status CSR and answer is late");
      if (is("ex_busy") &&  now.id_ex.ctrl.md_en)    waiting.hit("divide and answer is late");
      if (is("ex_busy") && !now.id_ex.ctrl.md_en)    waiting.hit("slow float and answer is late");
      if (is("lsu_req_stall"))                       waiting.hit("memory is busy and answer is late");
     end

    // The rest only when the instruction really leaves EX
    if (!in_ex.valid || (in_ex.row < 0) || is("ex_mem_hold") || is("ex_mem_bubble")) return;

    if (now.id_ex.ctrl.branch)
     begin
      branches.hit2(name_of(in_ex.row), is("ex_redirect_valid") ? "taken" : "not taken");
     end
    if (is("ex_redirect_valid"))
     begin
      if (get("ex_redirect_pc")[1]) branches.hit("jump to the middle of a word");
      if (jumped)                   branches.hit("taken branch right after a taken branch");
     end
    jumped = is("ex_redirect_valid");
    if (now.id_ex.ctrl.fp_en) look_at_float();
    if (now.id_ex.ctrl.mem_read || now.id_ex.ctrl.mem_write)
     begin
      if (positions.hits.exists({name_of(in_ex.row), " / byte 0"}))
       begin
        logic [31:0] address = now.id_ex.rs1_data + now.id_ex.imm;
        positions.hit2(name_of(in_ex.row), $sformatf("byte %0d", address[1:0]));
       end
     end
  endfunction

  function void look_at_float();
    string operation;
    string how;

    case (now.id_ex.ctrl.fp_op)
     FP_ADD, FP_SUB                       : operation = "add or subtract";
     FP_MUL                               : operation = "multiply";
     FP_DIV                               : operation = "divide";
     FP_SQRT                              : operation = "square root";
     FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD : operation = "multiply and add";
     FP_CVT_W_S, FP_CVT_WU_S              : operation = "float to integer";
     FP_CVT_S_W, FP_CVT_S_WU              : operation = "integer to float";
     default                              : operation = "";
    endcase
    case (now.id_ex.ctrl.fp_rm)
     RM_RNE  : how = "nearest even";
     RM_RTZ  : how = "to zero";
     RM_RDN  : how = "down";
     RM_RUP  : how = "up";
     default : how = "nearest away";
    endcase
    if (operation != "") rounding.hit2(operation, how);

    if (is("fflags_we"))
     begin
      if (get("fflags")[4]) float_flags.hit("invalid");
      if (get("fflags")[3]) float_flags.hit("divide by zero");
      if (get("fflags")[2]) float_flags.hit("overflow");
      if (get("fflags")[1]) float_flags.hit("underflow");
      if (get("fflags")[0]) float_flags.hit("inexact");
     end
  endfunction

  // ---------------------------------------------------------------------------
  // Data port, memories, protection
  // ---------------------------------------------------------------------------

  function void look_at_memory();
    if (is("data_req.req") && is("data_rsp.gnt"))
     begin
      memories.hit2(place_of(get("data_req.addr")), now.id_ex.ctrl.amo_en   ? "atomic" :
                                                    now.id_ex.ctrl.mem_read ? "load"   : "store");
      if (now.id_ex.ctrl.amo_en && (now.id_ex.ctrl.amo_op == AMO_SC)) atomics.hit("SC writes");
     end
    if (now.id_ex.valid && now.id_ex.ctrl.amo_en && (now.id_ex.ctrl.amo_op == AMO_SC) && !is("ex_kill") && !is("ex_stall"))
     begin
      if (!is("data_req.req") && !is("lsu_exc.valid"))                             atomics.hit("SC without a reservation");
      if (in_mem.valid && (in_mem.row >= 0) && (name_of(in_mem.row) == "lr.w"))    atomics.hit("SC directly behind its LR");
     end

    if (is("lsu_exc.valid"))
     begin
      if (get("lsu_exc.cause") inside {EXC_LOAD_MISALIGNED, EXC_STORE_MISALIGNED}) refused.hit("misaligned atomic");
      else foreach (rules[k]) if (now.broken_rules[k])                             refused.hit(rules[k]);

      if ((now.broken_rules[5:0] == 0) && (now.broken_rules[7:6] != 0))
       begin
        protection.hit2(now.id_ex.ctrl.mem_write ? "store" : "load", mode());
       end
     end

    if (now.itcm_corrected) bit_errors.hit2(data_from_itcm ? "ITCM data" : "ITCM fetch", "1 bit repaired");
    if (now.itcm_failed)    bit_errors.hit2(data_from_itcm ? "ITCM data" : "ITCM fetch", "2 bits found");
    if (now.dtcm_corrected) bit_errors.hit2("DTCM data", "1 bit repaired");
    if (now.dtcm_failed)    bit_errors.hit2("DTCM data", "2 bits found");
    data_from_itcm = is("data_req.req") && is("data_rsp.gnt") && (region_of(get("data_req.addr")) == REGION_ITCM);
  endfunction

  function string place_of(logic [31:0] address);
    case (region_of(address))
     REGION_ROM    : place_of = "boot ROM";
     REGION_ITCM   : place_of = "ITCM";
     REGION_DTCM   : place_of = "DTCM";
     REGION_SRAM   : place_of = "SRAM";
     REGION_PERIPH : place_of = "device";
     REGION_FLASH  : place_of = "flash";
     default       : place_of = "nothing";
    endcase
  endfunction

  function void write_transfer(ahb_item item);
    string how = item.write ? "write" : "read";

    case (item.waits)
     0                         : bus.hit2("0 waits", how);
     1                         : bus.hit2("1 wait", how);
     2, 3                      : bus.hit2("2 to 3 waits", how);
     4, 5, 6, 7                : bus.hit2("4 to 7 waits", how);
     8, 9, 10, 11, 12, 13, 14, 15 : bus.hit2("8 to 15 waits", how);
     16                        : bus.hit2("16 waits", how);
     default                   : bus.hit2("never", how);
    endcase
    if (item.answer == ERROR)  bus.hit2("error", how);
    if (item.write)            bus.hit((item.size == 0) ? "write of a byte" : (item.size == 1) ? "write of a half-word" : "write of a word");
    if (item.lock)             bus.hit("locked");
    bus.hit(item.machine ? "in machine mode" : "in user mode");
  endfunction

  // ---------------------------------------------------------------------------
  // WB: finished instructions, CSRs
  // ---------------------------------------------------------------------------

  function void look_at_wb();
    if (!in_wb.valid || !is("mem_wb.valid") || (in_wb.row < 0)) return;
    if (is("mem_wb.exc.valid")) return;

    instructions.hit(name_of(in_wb.row));
    if (in_wb.is_short) short_instructions.hit(short_name(in_wb.half));
    if (OPCODES[in_wb.row].match[6:0] == 7'h73) look_at_csr();
  endfunction

  function void look_at_csr();
    csr_addr_e  csr   = csr_addr_e'(in_wb.bits[31:20]);
    logic [2:0] kind  = in_wb.bits[14:12];
    bit         write = (kind[1:0] == 2'b01) || (in_wb.bits[19:15] != 0);
    bit         read  = (kind[1:0] != 2'b01) || (in_wb.bits[11:7]  != 0);

    if (kind == 0) return;             // ECALL, EBREAK, MRET, WFI
    if (read)  csrs.hit2(csr_name(csr), "read");
    if (write) csrs.hit2(csr_name(csr), "write");

    if ((csr == CSR_MNXTI) && read)
     begin
      interrupts.hit((get("rf_data") != 0) ? "mnxti finds the next one" : "mnxti finds nothing");
     end
    if (write && (csr inside {CSR_PMPCFG0, CSR_PMPCFG1}))
     begin
      for (int k = 0; k < 8; k++)
       begin
        pmp_cfg_t rule = get(k < 4 ? "pmpcfg0" : "pmpcfg1") >> (8 * (k % 4));
        string    who  = rule.lock ? "locked for both modes" : "for user mode";
        case (rule.mode)
         PMP_TOR   : regions.hit2("from-to (TOR)", who);
         PMP_NA4   : regions.hit2("4 bytes (NA4)", who);
         PMP_NAPOT : regions.hit2("2^n bytes (NAPOT)", who);
         default   : ;
        endcase
       end
     end
  endfunction

  function string csr_name(csr_addr_e csr);
    string name = csr.name();
    csr_name = name.substr(4, name.len() - 1);
    csr_name = csr_name.tolower();
  endfunction

  // ---------------------------------------------------------------------------
  // Exceptions and interrupts
  // ---------------------------------------------------------------------------

  function void look_at_traps();
    string kind = view.kind_in_ex();

    if (is("trap_valid"))
     begin
      killed_by_trap.hit(kind);
      if (now.mem_wb.exc.vec)                                exceptions.hit("address of a handler can not be read");
      else if (is("mem_wb.exc.valid"))                       exceptions.hit2(cause_name(get("mem_wb.exc.cause")), mode());
      else if (now.mem_wb.sys.ebreak)                        exceptions.hit2("breakpoint", mode());
      else                                                   exceptions.hit2("environment call", mode());
      if (!is("priv_mode"))                                  modes.hit("user to machine by an exception");
      if (ctrl_names[get("ctrl_state")] == "IRQ_DRAIN")      interrupts.hit("an older exception comes first");
      if (is("reserved"))                                    atomics.hit("reservation lost in a trap");
     end

    if (is("irq_accept"))
     begin
      stopped_by_irq.hit(kind);
      if (is("core_sleep") || (ctrl_names[get("ctrl_state")] == "SLEEP")) interrupts.hit("while the core sleeps");
     end

    if (is("irq_commit"))
     begin
      interrupts.hit(is("priv_mode") ? "in machine mode" : "in user mode");
      if (!is("priv_mode"))                                  modes.hit("user to machine by an interrupt");
      if (get("active_level") != 0)                          interrupts.hit("inside another handler");
      interrupts.hit((get("irq.id") == 7) ? "from the timer" : "from outside");
     end

    if (is("mret_valid"))
     begin
      modes.hit((get("mstatus")[12:11] == PRIV_M) ? "machine to machine by MRET" : "machine to user by MRET");
     end
    if ((ctrl_names[get("ctrl_state")] == "SLEEP") && is("irq_wake") && !is("irq_accept"))
     begin
      interrupts.hit("core wakes up without a handler");
     end
  endfunction

  function string cause_name(int cause);
    case (cause)
     EXC_INSTR_ACCESS_FAULT : cause_name = "instruction access fault";
     EXC_ILLEGAL_INSTR      : cause_name = "illegal instruction";
     EXC_BREAKPOINT         : cause_name = "breakpoint";
     EXC_LOAD_MISALIGNED    : cause_name = "load misaligned";
     EXC_LOAD_ACCESS_FAULT  : cause_name = "load access fault";
     EXC_STORE_MISALIGNED   : cause_name = "store misaligned";
     EXC_STORE_ACCESS_FAULT : cause_name = "store access fault";
     default                : cause_name = "environment call";
    endcase
  endfunction

  // ---------------------------------------------------------------------------
  // From one cycle to the next: state machines, cache, two branches in a row
  // ---------------------------------------------------------------------------

  function logic [63:0] one_cycle_ago(string signal);   // its value one cycle ago
    one_cycle_ago = last.value[cfg.dut.index(signal)];
  endfunction

  function string step(words_t names, string signal);
    int from = one_cycle_ago(signal);
    int to   = get(signal);
    step = (from == to) ? "" : {names[from], " to ", names[to]};
  endfunction

  function void look_at_steps();
    string s;

    // A step that is not in the plan is an error.
    s = step(ctrl_names, "ctrl_state");
    if (s != "") ctrl_steps.hit(s);
    s = step(lsu_names, "lsu_state");
    if (s != "") lsu_steps.hit(s);
    s = step(cache_names, "cache_state");
    if (s != "") cache_steps.hit(s);

    // One cycle after an interrupt is taken, the jump to its handler goes out.
    if (one_cycle_ago("irq_commit")) interrupts.hit(is("redirect_vec") ? "own handler" : "common handler");

    if (cache_names[one_cycle_ago("cache_state")] == "LOOKUP")
     begin
      cache.hit((cache_names[get("cache_state")] == "REFILL_REQ") ? "miss" : "hit");
     end
    if (cache_names[get("cache_state")] == "REFILL")
     begin
      if (is("ex_fence_i"))          cache.hit("FENCE.I while a line is coming");
      else if (is("redirect_valid")) cache.hit("jump away while a line is coming");
     end
  endfunction

  // ===========================================================================
  // 3. The reset comes. The program sequence calls this.
  // ===========================================================================

  function void reset_comes();
    if (last == null) return;
    now      = last;
    view.now = last;
    if (is("ex_busy") &&  now.id_ex.ctrl.md_en)                      resets.hit("a divide");
    if (is("ex_busy") && !now.id_ex.ctrl.md_en)                      resets.hit("a slow float");
    if (is("lsu_resp_stall") || is("lsu_req_stall"))                 resets.hit("an open access to a memory");
    if (cache_names[get("cache_state")] == "REFILL")                 resets.hit("a cache line on its way");
    if (ctrl_names[get("ctrl_state")] == "SLEEP")                    resets.hit("the core sleeps");
    if (is("irq_accept") || (ctrl_names[get("ctrl_state")] == "IRQ_DRAIN")) resets.hit("an interrupt is accepted");
    if (view.happens("half a store"))                                resets.hit("a store over two words");
  endfunction

  // ===========================================================================
  // 4. Names of instructions
  // ===========================================================================

  function string name_of(int row);
    name_of = $sformatf("%0s", OPCODES[row].name);
  endfunction

  int rows [128][$];                             // rows of the table with this opcode

  function int find_row(logic [31:0] bits);
    int list [$];

    if (rows[7'h37].size() == 0) foreach (OPCODES[k]) rows[OPCODES[k].match[6:0]].push_back(k);

    list     = rows[bits[6:0]];
    find_row = -1;
    foreach (list[k]) if ((bits & OPCODES[list[k]].mask) == OPCODES[list[k]].match) find_row = list[k];
  endfunction

  function string short_name(logic [15:0] h);
    case ({h[1:0], h[15:13]})
     5'b00_000 : short_name = "c.addi4spn";
     5'b00_010 : short_name = "c.lw";
     5'b00_110 : short_name = "c.sw";
     5'b01_000 : short_name = (h[11:7] == 0) ? "c.nop" : "c.addi";
     5'b01_001 : short_name = "c.jal";
     5'b01_010 : short_name = "c.li";
     5'b01_011 : short_name = (h[11:7] == 2) ? "c.addi16sp" : "c.lui";
     5'b01_100 :
      begin
       case (h[11:10])
        2'b00   : short_name = "c.srli";
        2'b01   : short_name = "c.srai";
        2'b10   : short_name = "c.andi";
        default : short_name = (h[6:5] == 0) ? "c.sub" : (h[6:5] == 1) ? "c.xor" : (h[6:5] == 2) ? "c.or" : "c.and";
       endcase
      end
     5'b01_101 : short_name = "c.j";
     5'b01_110 : short_name = "c.beqz";
     5'b01_111 : short_name = "c.bnez";
     5'b10_000 : short_name = "c.slli";
     5'b10_010 : short_name = "c.lwsp";
     5'b10_100 :
      begin
       if (!h[12]) short_name = (h[6:2] == 0) ? "c.jr" : "c.mv";
       else        short_name = (h[6:2] != 0) ? "c.add" : (h[11:7] == 0) ? "c.ebreak" : "c.jalr";
      end
     default   : short_name = "c.swsp";
    endcase
  endfunction

  // ===========================================================================
  // 5. Report
  // ===========================================================================

  function void report_phase(uvm_phase phase);
    string file;

    `uvm_info("COVERAGE", plan.summary(), UVM_NONE)
    if ($value$plusargs("coverage=%s", file)) plan.save(file);
  endfunction
endclass
