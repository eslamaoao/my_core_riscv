// -----------------------------------------------------------------------------
// File   : rv_rt_scoreboard.svh
// Owner  : Eslam Ashraf
// Brief  : Compares the RTL with the HTML core explorer
// -----------------------------------------------------------------------------
// Five checks, from the easiest to understand to the most exact:
//
//   1. instructions   every finished instruction: the same address, the same register, the
//                     same value, or the same trap
//   2. bus            every transfer on the AHB bus is one that the page wants, with the same
//                     bytes
//   3. signals        136 signals of the core, in every clock cycle
//   4. end            all registers, the memory, the UART and the LEDs after the program
//   5. bit errors     every report names a word that UVM has really damaged
//
// After the first difference everything else is different too. So the scoreboard reports it,
// tells where to look in the page, and is silent until the next program.
// -----------------------------------------------------------------------------

`uvm_analysis_imp_decl(_rtl)
`uvm_analysis_imp_decl(_page)
`uvm_analysis_imp_decl(_transfer)

class rv_rt_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(rv_rt_scoreboard)

  uvm_analysis_imp_rtl       #(probe_cycle, rv_rt_scoreboard)    rtl_in;
  uvm_analysis_imp_page      #(page_cycle, rv_rt_scoreboard)     page_in;
  uvm_analysis_imp_transfer  #(ahb_item, rv_rt_scoreboard)       transfer_in;
  uvm_analysis_imp_bit_error #(bit_error_item, rv_rt_scoreboard) bit_error_in;

  rv_rt_env_cfg   cfg;
  rv_rt_reference reference;
  event           difference;                    // for the test: this program is over

  // This program
  string          title;
  bit             failed;

  // What the RTL has done, and the page not yet: it works some cycles behind the RTL
  probe_cycle     waiting [$];
  ahb_item        waiting_transfers [$];

  // An access that the page has sent to the bus. The transfers must bring exactly these bytes.
  typedef struct
  {
    bit [31:0] address;                          // of the word
    bit        write;
    bit [3:0]  bytes;
    bit [31:0] data;
    bit        lock;                             // atomic: nobody may come in between
  } access_t;

  access_t        accesses [$];
  int             damaged [bit [31:0]];          // words with bit errors: number of wrong bits
  words_t         shown;                         // signals of a difference, for the live view

  // All programs
  int             programs     = 0;
  int             bad_programs = 0;
  int             cycles       = 0;
  int             instructions = 0;
  int             traps        = 0;
  int             transfers    = 0;

  // Places of some signals in the list
  int             wb_valid, wb_pc, rf_we, rf_rd, rf_data, trap_valid;
  int             req, req_address, req_write, req_bytes, req_data, req_lock, grant;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    rtl_in       = new("rtl_in", this);
    page_in      = new("page_in", this);
    transfer_in  = new("transfer_in", this);
    bit_error_in = new("bit_error_in", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(rv_rt_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CONFIG", "no cfg")
    wb_valid    = cfg.dut.index("mem_wb.valid");
    wb_pc       = cfg.dut.index("mem_wb.pc");
    rf_we       = cfg.dut.index("rf_we");
    rf_rd       = cfg.dut.index("rf_rd");
    rf_data     = cfg.dut.index("rf_data");
    trap_valid  = cfg.dut.index("trap_valid");
    req         = cfg.dut.index("data_req.req");
    req_address = cfg.dut.index("data_req.addr");
    req_write   = cfg.dut.index("data_req.we");
    req_bytes   = cfg.dut.index("data_req.be");
    req_data    = cfg.dut.index("data_req.wdata");
    req_lock    = cfg.dut.index("data_req.lock");
    grant       = cfg.dut.index("data_rsp.gnt");
  endfunction

  function void start_program(string title);
    this.title = title;
    failed     = 0;
    waiting.delete();
    waiting_transfers.delete();
    accesses.delete();
    damaged.delete();
    programs++;
  endfunction

  // ---------------------------------------------------------------------------
  // Signals and instructions
  // ---------------------------------------------------------------------------

  function void write_rtl(probe_cycle now);
    if (cfg.compare) waiting.push_back(now);
    if (now.itcm_corrected || now.itcm_failed) check_report(now, "ITCM", now.itcm_error_address, now.itcm_failed);
    if (now.dtcm_corrected || now.dtcm_failed) check_report(now, "DTCM", now.dtcm_error_address, now.dtcm_failed);
  endfunction

  function void write_page(page_cycle page);
    probe_cycle rtl = waiting.pop_front();

    if (failed) return;
    cycles++;
    compare_instruction(rtl, page);
    if (!failed) compare_signals(rtl, page);
    remember_access(page);
    while ((waiting_transfers.size() > 0) && (waiting_transfers[0].cycle <= rtl.cycle))
     begin
      compare_transfer(waiting_transfers.pop_front());
     end
  endfunction

  function bit same(probe_cycle rtl, page_cycle page, int k);
    same = ((rtl.value[k] & page.care[k]) === (page.value[k] & page.care[k]));
  endfunction

  // Does the finished instruction do the same in both?
  function void compare_instruction(probe_cycle rtl, page_cycle page);
    string in_rtl, in_page;

    if (!page.value[wb_valid] || !same(rtl, page, wb_valid)) return;
    instructions++;
    if (page.value[trap_valid]) traps++;

    in_page = in_words(page.value[wb_pc], page.value[rf_we], page.value[rf_rd], page.value[rf_data], page.value[trap_valid]);
    `uvm_info("INSTRUCTION", $sformatf("cycle %0d  %s", rtl.cycle + 1, in_page), UVM_HIGH)

    if (same(rtl, page, wb_pc) && same(rtl, page, trap_valid) && same(rtl, page, rf_we) &&
        same(rtl, page, rf_rd) && same(rtl, page, rf_data)) return;
    in_rtl = in_words(rtl.value[wb_pc], rtl.value[rf_we], rtl.value[rf_rd], rtl.value[rf_data], rtl.value[trap_valid]);
    report_difference(rtl.cycle, $sformatf("an instruction is different. Page: %s. RTL: %s", in_page, in_rtl),
                      list_of(different_signals(rtl, page)));
  endfunction

  // For example "10000010: x5 = 0000000c"
  function string in_words(bit [31:0] pc, bit writes, int rd, bit [31:0] data, bit traps);
    in_words = $sformatf("%h: %s", pc, traps  ? "traps" :
                                       writes ? $sformatf("x%0d = %h", rd, data) : "writes no register");
  endfunction

  // Is any of the 136 signals different?
  function void compare_signals(probe_cycle rtl, page_cycle page);
    words_t signals = different_signals(rtl, page);
    string  text    = (signals.size() == 1) ? "1 signal is different" : $sformatf("%0d signals are different", signals.size());

    if (signals.size() > 0) report_difference(rtl.cycle, text, list_of(signals));
  endfunction

  // "name, value in the page, value in the RTL", for all signals that differ
  function words_t different_signals(probe_cycle rtl, page_cycle page);
    words_t signals;

    for (int k = 0; k < SIGNALS; k++)
     begin
      if (!same(rtl, page, k))
       begin
        signals.push_back($sformatf("%s %0h %0h", cfg.dut.names[k], page.value[k], rtl.value[k]));
       end
     end
    return signals;
  endfunction

  // The first ones, for the log and for the live view
  function string list_of(words_t signals);
    string name, page_value, rtl_value;

    for (int k = 0; (k < signals.size()) && (k < 12); k++)
     begin
      void'($sscanf(signals[k], "%s %s %s", name, page_value, rtl_value));
      list_of = {list_of, $sformatf("\n      %-20s page %s, RTL %s", name, page_value, rtl_value)};
      shown.push_back({"signal ", signals[k]});
     end
  endfunction

  // ---------------------------------------------------------------------------
  // Bus
  // ---------------------------------------------------------------------------

  function void remember_access(page_cycle page);
    if (page.value[req] && page.value[grant] && on_the_bus(32'(page.value[req_address])))
     begin
      accesses.push_back('{address: page.value[req_address], write: page.value[req_write],
                           bytes: page.value[req_bytes], data: page.value[req_data], lock: page.value[req_lock]});
     end
  endfunction

  function bit on_the_bus(bit [31:0] address);
    on_the_bus = region_of(address) inside {REGION_SRAM, REGION_PERIPH, REGION_FLASH};
  endfunction

  function void write_transfer(ahb_item item);
    if (cfg.compare) waiting_transfers.push_back(item);
  endfunction

  function void compare_transfer(ahb_item item);
    bit [3:0]  bytes = (item.size == 0) ? 4'b0001 : (item.size == 1) ? 4'b0011 : 4'b1111;
    bit [31:0] lanes;

    if (failed) return;
    transfers++;
    bytes <<= item.address[1:0];
    foreach (lanes[k]) lanes[k] = bytes[k / 8];

    if (accesses.size() == 0)
     begin
      report_difference(item.cycle, $sformatf("transfer on the bus that the page does not want, address %h", item.address));
      return;
     end
    if ((accesses[0].address[31:2] != item.address[31:2]) || (accesses[0].write != item.write) || (accesses[0].lock != item.lock) ||
        (item.write && ((bytes & ~accesses[0].bytes) != 0 || ((item.data ^ accesses[0].data) & lanes) != 0)))
     begin
      report_difference(item.cycle, "transfer on the bus is different", $sformatf(
        "\n      RTL  address %h, write %b, bytes %b, data %h, lock %b\n      page address %h, write %b, bytes %b, data %h, lock %b",
        item.address, item.write, bytes, item.data, item.lock,
        accesses[0].address, accesses[0].write, accesses[0].bytes, accesses[0].data, accesses[0].lock));
      return;
     end

    // A store of an unusual size needs two transfers. The access is done when all bytes are.
    if (item.write && (item.answer == OKAY)) accesses[0].bytes &= ~bytes;
    else                                     accesses[0].bytes = 0;
    if (accesses[0].bytes == 0) void'(accesses.pop_front());
  endfunction

  // ---------------------------------------------------------------------------
  // Reports of bit errors
  // ---------------------------------------------------------------------------
  // The page reports them one cycle earlier than the RTL, so it can not be the judge here. But
  // UVM knows which words it has damaged itself.

  function void write_bit_error(bit_error_item item);
    damaged[item.address] = item.bits;
  endfunction

  function void check_report(probe_cycle now, string memory, bit [31:0] address, bit two_bits);
    if (failed) return;
    if (!damaged.exists(address) || (damaged[address] != (two_bits ? 2 : 1)))
     begin
      report_difference(now.cycle, $sformatf("the %s reports %s in %h, and this is not true", memory,
                                             two_bits ? "2 wrong bits" : "1 wrong bit", address));
     end
  endfunction

  // ---------------------------------------------------------------------------
  // End of a program
  // ---------------------------------------------------------------------------

  function void check_end();
    logic [31:0] registers [32];
    logic [31:0] memory [int unsigned];
    logic [31:0] leds;
    string       uart;

    if (!cfg.compare || failed) return;
    if (accesses.size() > 0)
     begin
      report_difference(-1, $sformatf("the page wants an access to %h, and it never came to the bus", accesses[0].address));
      return;
     end
    reference.page.final_state(registers, memory, uart, leds);

    for (int r = 1; r < 32; r++)
     begin
      if (cfg.dut.read_register(r) !== registers[r])
       begin
        report_difference(-1, $sformatf("x%0d at the end: page %h, RTL %h", r, registers[r], cfg.dut.read_register(r)));
        return;
       end
     end
    foreach (memory[address])
     begin
      if (cfg.dut.read_word(address) !== memory[address])
       begin
        report_difference(-1, $sformatf("memory %h at the end: page %h, RTL %h", address, memory[address], cfg.dut.read_word(address)));
        return;
       end
     end
    if (cfg.chip.uart != uart) report_difference(-1, $sformatf("UART: page %s, RTL %s", uart, cfg.chip.uart));
    if (cfg.chip.leds != leds) report_difference(-1, $sformatf("LEDs: page %h, RTL %h", leds, cfg.chip.leds));
  endfunction

  // ---------------------------------------------------------------------------
  // Reports
  // ---------------------------------------------------------------------------

  // "text" is one line, "details" can be more. The page counts its cycles from 1, so the
  // messages do the same. A cycle of -1 means "after the program".
  function void report_difference(int cycle, string text, string details = "");
    failed = 1;
    bad_programs++;
    `uvm_error("SCOREBOARD", $sformatf("%s, %s: %s%s\n      %s", title,
               (cycle < 0) ? "after the program" : $sformatf("cycle %0d", cycle + 1), text, details, (cycle < 0) ? "" : reference.page.where(cycle)))
    reference.page.say($sformatf("difference %0d %s", cycle + 1, text));
    foreach (shown[k]) reference.page.say(shown[k]);
    shown.delete();
    ->difference;
  endfunction

  function void report_phase(uvm_phase phase);
    if (!cfg.compare) return;
    `uvm_info("SCOREBOARD", $sformatf({"%0d programs, %0d clock cycles, %0d instructions, %0d traps, %0d bus transfers ",
              "compared with the page. %0d programs were different"},
              programs, cycles, instructions, traps, transfers, bad_programs), UVM_NONE)
  endfunction

  function void check_phase(uvm_phase phase);
    if (cfg.compare && (cycles == 0)) `uvm_error("SCOREBOARD", "nothing was compared")
  endfunction
endclass
