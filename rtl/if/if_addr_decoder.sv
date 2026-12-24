// -----------------------------------------------------------------------------
// File   : if_addr_decoder.sv
// Owner  : Eslam Ashraf
// Brief  : Block B2: which memory holds this word?
// Spec   : IF stage specification, section 6
// -----------------------------------------------------------------------------
// The core runs code only from the boot ROM, the ITCM and the flash. Any other
// address gives an instruction access fault, so data can never be run as code.
// -----------------------------------------------------------------------------

module if_addr_decoder
  import memory_map_pkg::*;
(
  input  logic [31:0] i_addr,

  output logic        o_in_rom,
  output logic        o_in_itcm,
  output logic        o_in_flash
);

assign o_in_rom   = in_range(i_addr, ROM_BASE,   ROM_BYTES);
assign o_in_itcm  = in_range(i_addr, ITCM_BASE,  ITCM_BYTES);
assign o_in_flash = in_range(i_addr, FLASH_BASE, FLASH_BYTES);

endmodule
