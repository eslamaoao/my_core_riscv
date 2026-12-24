// -----------------------------------------------------------------------------
// File   : boot_rom.sv
// Owner  : Eslam Ashraf
// Brief  : The first code after reset. Nobody can change it.
// Spec   : IF stage specification, section 9 (R10); requirement REQ-BOOT-003
// -----------------------------------------------------------------------------
// INIT_FILE holds the program, one 32-bit word in hex per line. It is built from
// fw/boot/boot.s, see fw/README.md.
// -----------------------------------------------------------------------------

module boot_rom
#(
  parameter int unsigned WORDS     = 8192,
  parameter              INIT_FILE = "fw/boot/boot_rom.hex"
)
(
  input  logic                     i_clk,
  input  logic                     i_en,
  input  logic [$clog2(WORDS)-1:0] i_addr,
  output logic [31:0]              o_rdata      // one cycle after the address
);

logic [31:0] mem [0:WORDS-1];

// The words after the program are 0. That is an illegal instruction, so a program that
// runs too far traps.
initial
 begin
  for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;
  if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
 end

always_ff @(posedge i_clk)
 begin
  if (i_en) o_rdata <= mem[i_addr];
 end

endmodule
