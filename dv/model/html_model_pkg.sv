// -----------------------------------------------------------------------------
// File   : html_model_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : The HTML core explorer as a SystemVerilog class
// -----------------------------------------------------------------------------
//   core_program    a program for the core: memory, start values, and what happens when
//   model_inputs    what happens outside the core in one clock cycle
//   html_model      starts the page, loads programs into it, and runs it cycle by cycle
//
// The work is done by html_model.js. html_model_dpi.c connects the two.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package html_model_pkg;

import uvm_pkg::*;
import probe_pkg::*;

import "DPI-C" function int    html_model_start (input string command);
import "DPI-C" function int    html_model_send  (input string text);
import "DPI-C" function string html_model_line  ();
import "DPI-C" function void   html_model_stop  ();
import "DPI-C" function int    html_model_ready ();
import "DPI-C" function int    html_model_send_cycle (input  int unsigned     request [0:7]);
import "DPI-C" function int    html_model_get_cycle  (output longint unsigned value   [0:SIGNALS-1],
                                                      output longint unsigned care    [0:SIGNALS-1],
                                                      output int unsigned     status  [0:3],
                                                      input  int              signals);

// =============================================================================
// A program
// =============================================================================

// Something that has to happen in a certain clock cycle of the program
typedef struct
{
  int        cycle;
  string     what;                     // irq, flip or switches
  bit [31:0] a;                        // line, address, or value
  int        b;                        // number of wrong bits
} program_event_t;

class core_program extends uvm_object;
  `uvm_object_utils(core_program)

  string          title;
  logic [31:0]    boot_address;
  logic [31:0]    trap_address;
  int             waits [4];           // of the page: SRAM, peripherals, flash data, flash word
  logic [31:0]    memory    [int unsigned];
  logic [31:0]    registers [32];
  logic [31:0]    csrs      [CSRS];
  logic [31:0]    interrupts [int];    // settings of the interrupt controller
  program_event_t events [$];

  function new(string name = "core_program");
    super.new(name);
  endfunction
endclass

// =============================================================================
// What happens outside the core in one clock cycle
// =============================================================================

typedef struct
{
  bit [63:0] irq;                      // lines that go up
  int        waits;                    // of a new bus transfer, or -1
  bit        error;                    // that transfer ends with an error
  int        flash_delay;              // cycles until the next word from the flash, or 0
  bit [31:0] flip_address;             // a word gets wrong bits
  int        flip_bits;                // this many, 0 = none
  bit [31:0] switches;
} model_inputs_t;

// =============================================================================
// The model
// =============================================================================

class html_model extends uvm_object;
  `uvm_object_utils(html_model)

  // The page needs some time for a cycle. So a cycle has two steps, send() and get(), and the
  // simulator does not have to wait between them.
  int              open = 0;                     // cycles that were sent, and have no answer yet
  bit              live = 0;                     // somebody watches in the browser
  bit              goes_on;                      // and already wants the next cycle

  // What the page says about the cycle of the last get()
  longint unsigned value [0:SIGNALS-1];
  longint unsigned care  [0:SIGNALS-1];          // a 0 bit = the page does not care
  bit              ended;                        // the program is in its last, endless loop
  int unsigned     finished;                     // instructions since the start
  bit [63:0]       user_irq;                     // lines that somebody raises in the live view

  function new(string name = "html_model");
    super.new(name);
  endfunction

  // Starts the page. "options" are settings of the core, for example "mulLat=2".
  function void start(string options, dut_access dut);
    string command = {"node dv/model/html_model.js ", options};
    string line;

    if (!html_model_start(command)) `uvm_fatal("HTML", {"cannot start: ", command})

    // Both sides must compare the same signals in the same order.
    for (int k = 0; k < SIGNALS; k++)
     begin
      line = html_model_line();
      if (line != {"name ", dut.names[k]})
       begin
        `uvm_fatal("HTML", $sformatf("signal %0d is \"%s\" in the RTL, and the page says \"%s\"", k, dut.names[k], line))
       end
     end
    if (html_model_line() != "end") `uvm_fatal("HTML", "the page has more signals than the RTL")
  endfunction

  function void stop();
    html_model_stop();
  endfunction

  // Loads a program: "page 3", "file my.s" or "random 17". Or "source" with a program text, or
  // "pieces 5" with the inner part of a program (html_model.js explains it).
  function core_program load(string what, string source = "");
    core_program result = core_program::type_id::create("program");
    string       line, word;
    logic [31:0] a, b;
    int          n, c;

    ask(what, source);
    goes_on = 0;
    forever
     begin
      line = html_model_line();
      n    = $sscanf(line, "%s", word);
      case (word)
       "title"    : result.title = line.substr(6, line.len() - 1);
       "boot"     : n = $sscanf(line, "boot %h %h", result.boot_address, result.trap_address);
       "waits"    : n = $sscanf(line, "waits %d %d %d %d", result.waits[0], result.waits[1], result.waits[2], result.waits[3]);
       "mem"      :
        begin
         n = $sscanf(line, "mem %h %h", a, b);
         result.memory[a] = b;
        end
       "reg"      :
        begin
         n = $sscanf(line, "reg %d %h", c, b);
         result.registers[c] = b;
        end
       "csr"      :
        begin
         n = $sscanf(line, "csr %d %h", c, b);
         result.csrs[c] = b;
        end
       "clic"     :
        begin
         n = $sscanf(line, "clic %d %h", c, b);
         result.interrupts[c] = b;
        end
       "irq"      :
        begin
         n = $sscanf(line, "irq %d %d", c, a);
         result.events.push_back('{c, "irq", a, 0});
        end
       "flip"     :
        begin
         int bits;
         n = $sscanf(line, "flip %d %h %d", c, a, bits);
         result.events.push_back('{c, "flip", a, bits});
        end
       "switches" :
        begin
         n = $sscanf(line, "switches %d %h", c, a);
         result.events.push_back('{c, "switches", a, 0});
        end
       "end"      : return result;
       "error"    : `uvm_fatal("HTML", line)
       default    : `uvm_fatal("HTML", {"the page has stopped: ", line})
      endcase
     end
  endfunction

  // The page starts to work on the next clock cycle.
  function void send(model_inputs_t inputs);
    int unsigned request [0:7];

    request[0] = inputs.irq[31:0];
    request[1] = inputs.irq[63:32];
    request[2] = inputs.waits;
    request[3] = inputs.error;
    request[4] = inputs.flash_delay;
    request[5] = inputs.flip_address;
    request[6] = inputs.flip_bits;
    request[7] = inputs.switches;
    if (!html_model_send_cycle(request)) `uvm_fatal("HTML", "the page has stopped")
    open++;
  endfunction

  // Gets the answer to the oldest cycle.
  function void get();
    int unsigned status [0:3];

    // In the live view it takes as long as somebody looks at the picture. Meanwhile the
    // simulator stops. dv/simulators.js lets it go on.
    if (live && !goes_on) while (html_model_ready() == 0) $stop;

    if (!html_model_get_cycle(value, care, status, SIGNALS)) `uvm_fatal("HTML", "the page has stopped")
    open--;
    ended    = status[0][0];
    goes_on  = status[0][1];
    finished = status[1];
    user_irq = {status[3], status[2]};
  endfunction

  // Which instruction was in which stage in this cycle?
  function string where(int cycle);
    ask($sformatf("where %0d", cycle));
    where = html_model_line();
    void'(html_model_line());                    // "end"
  endfunction

  // What must be in the registers and in the memory at the end of the program?
  function void final_state(ref logic [31:0] registers [32], ref logic [31:0] memory [int unsigned],
                            ref string uart, ref logic [31:0] leds);
    string       line, word;
    logic [31:0] a, b;
    int          n, c;

    memory.delete();
    ask("final");
    forever
     begin
      line = html_model_line();
      n    = $sscanf(line, "%s", word);
      case (word)
       "reg"   :
        begin
         n = $sscanf(line, "reg %d %h", c, b);
         registers[c] = b;
        end
       "mem"   :
        begin
         n = $sscanf(line, "mem %h %h", a, b);
         memory[a] = b;
        end
       "led"   : n = $sscanf(line, "led %h", leds);
       "uart"  : uart = (line.len() > 5) ? line.substr(5, line.len() - 1) : "";
       "end"   : return;
       default : `uvm_fatal("HTML", {"the page has stopped: ", line})
      endcase
     end
  endfunction

  // A message for the live view in the browser
  function void say(string text);
    void'(html_model_send({"say ", text}));
  endfunction

  // Every question needs an answer of its own. So answers that nobody wants any more go first.
  local function void ask(string what, string source = "");
    int lines = 0;

    while (open > 0) get();
    if (source != "")
     begin
      foreach (source[k]) if (source[k] == "\n") lines++;
      void'(html_model_send($sformatf("%s %0d", what, lines)));
      void'(html_model_send(source.substr(0, source.len() - 2)));
     end
    else if (!html_model_send(what))
     begin
      `uvm_fatal("HTML", "the page has stopped")
     end
  endfunction
endclass

endpackage
