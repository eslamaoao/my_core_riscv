// -----------------------------------------------------------------------------
// File   : rv_rt_chip.svh
// Owner  : Eslam Ashraf
// Brief  : The memories and devices outside the core
// -----------------------------------------------------------------------------
//   0x3000_0000   SRAM
//   0x4000_0000   UART: a write prints a character
//   0x4000_0010   LEDs
//   0x4000_0014   switches
//   0x4000_2000   timer                    not here: they are inside the design,
//   0x4000_8000   interrupt controller     behind the bridge to APB
//   0x6000_0000   flash
//
// The bus agent and the flash agent take their data from here.
// -----------------------------------------------------------------------------

class rv_rt_chip extends ahb_memory;
  `uvm_object_utils(rv_rt_chip)

  localparam bit [31:0] UART       = PERIPH_BASE + 32'h0000;
  localparam bit [31:0] LEDS       = PERIPH_BASE + 32'h0010;
  localparam bit [31:0] SWITCHES   = PERIPH_BASE + 32'h0014;
  localparam bit [31:0] DEAD_ONE   = PERIPH_BASE + 32'h0E00;   // a device that never answers
  localparam bit [31:0] BROKEN_ONE = PERIPH_BASE + 32'h0F00;   // a device that always reports an error
  localparam bit [31:0] TIMER      = PERIPH_BASE + 32'h2000;
  localparam bit [31:0] INTERRUPTS = PERIPH_BASE + 32'h8000;

  bit [31:0] words [int unsigned];
  bit [7:0]  leds;
  bit [31:0] switches;
  string     uart;                     // what was printed, two hexadecimal digits for a character

  function new(string name = "rv_rt_chip");
    super.new(name);
  endfunction

  function void clear();
    words.delete();
    leds     = '0;
    switches = '0;
    uart     = "";
  endfunction

  virtual function bit is_mine(bit [31:0] address);
    is_mine = !(address inside {[TIMER : TIMER + 32'h0F], [INTERRUPTS : INTERRUPTS + 32'hFF]});
  endfunction

  virtual function bit [31:0] read(bit [31:0] address);
    int unsigned word = address & ~32'd3;

    if (word == LEDS)             read = {24'd0, leds};
    else if (word == SWITCHES)    read = switches;
    else if (words.exists(word))  read = words[word];
    else                          read = 32'd0;
  endfunction

  virtual function void write(bit [31:0] address, bit [3:0] bytes, bit [31:0] data);
    int unsigned word  = address & ~32'd3;
    bit [31:0]   value = read(word);

    for (int i = 0; i < 4; i++) if (bytes[i]) value[8*i +: 8] = data[8*i +: 8];

    if (word == UART)      uart = {uart, $sformatf("%02x", data[7:0])};
    else if (word == LEDS) leds = data[7:0];
    else                   words[word] = value;
  endfunction
endclass
