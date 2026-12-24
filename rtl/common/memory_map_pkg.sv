// -----------------------------------------------------------------------------
// File   : memory_map_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Which memory is at which address
// Spec   : IF spec section 1 (boot ROM, ITCM, flash), MEM spec 3.1
// -----------------------------------------------------------------------------
// The team has not agreed on the memory map yet. The boot ROM, ITCM and flash
// addresses are the ones proposed in the IF spec. DTCM, SRAM and peripherals are
// the ones used in the core explorer. To move a memory, change it only here.
//
// Every base address must be a multiple of the size, and every size a power of
// two: then a compare of the upper address bits is enough.
// -----------------------------------------------------------------------------

package memory_map_pkg;

localparam logic [31:0] ROM_BASE    = 32'h0001_0000;
localparam logic [31:0] ITCM_BASE   = 32'h1000_0000;
localparam logic [31:0] DTCM_BASE   = 32'h2000_0000;
localparam logic [31:0] SRAM_BASE   = 32'h3000_0000;
localparam logic [31:0] PERIPH_BASE = 32'h4000_0000;
localparam logic [31:0] FLASH_BASE  = 32'h6000_0000;

localparam logic [31:0] ROM_BYTES    = 32'h0000_8000;     //  32 KB, 1 cycle
localparam logic [31:0] ITCM_BYTES   = 32'h0002_0000;     // 128 KB, 1 cycle
localparam logic [31:0] DTCM_BYTES   = 32'h0001_0000;     //  64 KB, 1 cycle
localparam logic [31:0] SRAM_BYTES   = 32'h0004_0000;     // 256 KB, on the bus
localparam logic [31:0] PERIPH_BYTES = 32'h0001_0000;     //  64 KB, on the bus
localparam logic [31:0] FLASH_BYTES  = 32'h0100_0000;     //  16 MB, on the bus

typedef enum logic [2:0]
{
  REGION_NONE,                       // no memory at this address
  REGION_ROM,
  REGION_ITCM,
  REGION_DTCM,
  REGION_SRAM,
  REGION_PERIPH,
  REGION_FLASH
} region_e;

function automatic logic in_range
(
  input logic [31:0] addr,
  input logic [31:0] base,
  input logic [31:0] bytes
);
  in_range = ((addr & ~(bytes - 32'd1)) == base);
endfunction

function automatic region_e region_of(input logic [31:0] addr);
  region_of = REGION_NONE;

  if (in_range(addr, ROM_BASE,    ROM_BYTES))    region_of = REGION_ROM;
  if (in_range(addr, ITCM_BASE,   ITCM_BYTES))   region_of = REGION_ITCM;
  if (in_range(addr, DTCM_BASE,   DTCM_BYTES))   region_of = REGION_DTCM;
  if (in_range(addr, SRAM_BASE,   SRAM_BYTES))   region_of = REGION_SRAM;
  if (in_range(addr, PERIPH_BASE, PERIPH_BYTES)) region_of = REGION_PERIPH;
  if (in_range(addr, FLASH_BASE,  FLASH_BYTES))  region_of = REGION_FLASH;
endfunction

endpackage
