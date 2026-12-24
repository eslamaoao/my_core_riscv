// -----------------------------------------------------------------------------
// File   : pmp_checker.sv
// Owner  : Eslam Ashraf
// Brief  : May the current privilege mode use this address?
// Spec   : IF stage specification, section 7
// -----------------------------------------------------------------------------
// Software gives up to 8 regions with rights (read, write, execute). All regions
// look at the address at the same time, and the one with the lowest number that
// matches decides.
//
//                     a region matches              no region matches
//   user mode         the rights of the region      not allowed
//   machine mode      always allowed, unless the    allowed
//                     region is locked
//
// IF has one of these for instruction fetches. The load/store unit has two,
// because an access that crosses a word has two addresses.
// -----------------------------------------------------------------------------

module pmp_checker
  import core_pkg::*;
(
  input  logic [31:0] i_addr,
  input  priv_mode_e  i_priv_mode,
  input  pmp_t        i_pmp,

  // The rights that the access needs. An AMO needs two: read and write.
  input  logic        i_read,
  input  logic        i_write,
  input  logic        i_exec,

  output logic        o_allow
);

logic [31:0]            word;          // address / 4, like the region addresses
logic [PMP_REGIONS-1:0] match;
logic                   found;
pmp_cfg_t               rule;          // the region that decides
logic                   has_rights;

assign word = {2'b00, i_addr[31:2]};

// -----------------------------------------------------------------------------
// 1. Which regions hold the address?
// -----------------------------------------------------------------------------

function automatic logic in_region
(
  input pmp_mode_e   mode,
  input logic [31:0] word,
  input logic [31:0] bottom,           // PMP_TOR: where the region starts
  input logic [31:0] top               // the address register of the region
);
  logic [31:0] ignore;                 // PMP_NAPOT: address bits inside the region

  ignore = top ^ (top + 32'd1);

  unique case (mode)
   PMP_TOR   : in_region = (word >= bottom) && (word < top);
   PMP_NA4   : in_region = (word == top);
   PMP_NAPOT : in_region = ((word | ignore) == (top | ignore));
   default   : in_region = 1'b0;
  endcase
endfunction

always_comb
 begin
  for (int i = 0; i < PMP_REGIONS; i++)
   begin
    match[i] = in_region(i_pmp.cfg[i].mode, word,
                         (i == 0) ? 32'd0 : i_pmp.addr[(i == 0) ? 0 : i-1], i_pmp.addr[i]);
   end
 end

// -----------------------------------------------------------------------------
// 2. The lowest one decides
// -----------------------------------------------------------------------------

always_comb
 begin
  found = 1'b0;
  rule  = '0;

  for (int i = PMP_REGIONS-1; i >= 0; i--)
   begin
    if (match[i])
     begin
      found = 1'b1;
      rule  = i_pmp.cfg[i];
     end
   end
 end

assign has_rights = (rule.r || !i_read) && (rule.w || !i_write) && (rule.x || !i_exec);

always_comb
 begin
  if (i_priv_mode == PRIV_M)
   begin
    o_allow = !found || !rule.lock || has_rights;
   end
  else
   begin
    o_allow = found && has_rights;
   end
 end

endmodule
