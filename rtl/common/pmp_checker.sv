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
// IF has two of these: one for the target of a redirect, one for the next word. The
// load/store unit also has two, because an access that crosses a word has two addresses.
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

// A PMP_TOR region starts at the address of the region before it (the first one at 0) and
// ends at its own address. So one compare with each address is enough for both ends.

logic [PMP_REGIONS-1:0] below;         // word < address of the region
logic [PMP_REGIONS-1:0] same_block;    // PMP_NAPOT: only bits inside the region differ
logic [31:0]            ignore;        // these bits

always_comb
 begin
  for (int i = 0; i < PMP_REGIONS; i++)
   begin
    ignore        = i_pmp.addr[i] ^ (i_pmp.addr[i] + 32'd1);
    below[i]      = (word < i_pmp.addr[i]);
    same_block[i] = ((word | ignore) == (i_pmp.addr[i] | ignore));
   end
 end

always_comb
 begin
  for (int i = 0; i < PMP_REGIONS; i++)
   begin
    unique case (i_pmp.cfg[i].mode)
     PMP_TOR   : match[i] = below[i] && ((i == 0) || !below[(i == 0) ? 0 : i-1]);
     PMP_NA4   : match[i] = (word == i_pmp.addr[i]);
     PMP_NAPOT : match[i] = same_block[i];
     default   : match[i] = 1'b0;
    endcase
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
