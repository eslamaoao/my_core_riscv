// -----------------------------------------------------------------------------
// File   : data_demux.sv
// Owner  : Eslam Ashraf
// Brief  : Sends each data access to the right memory
// Spec   : MEM stage specification, section 2.5
// -----------------------------------------------------------------------------
//                       +--> DTCM                 1 cycle, private
//   load/store unit ----+--> ITCM and boot ROM    1 cycle, shared with IF
//                       +--> bus bridge           SRAM, flash, peripherals
//
// The load/store unit has at most one open request, so only one of the three can
// answer in a cycle. It has already checked the address: one that belongs to nobody
// never comes here.
// -----------------------------------------------------------------------------

module data_demux
  import core_pkg::*, memory_map_pkg::*;
(
  input  data_req_t   i_req,
  output data_rsp_t   o_rsp,

  output data_req_t   o_dtcm_req,
  input  data_rsp_t   i_dtcm_rsp,

  output data_req_t   o_itcm_req,
  output logic        o_itcm_rom_sel,
  input  data_rsp_t   i_itcm_rsp,

  output data_req_t   o_bus_req,
  input  data_rsp_t   i_bus_rsp
);

region_e region;
logic    to_dtcm;
logic    to_itcm;

assign region  = region_of(i_req.addr);
assign to_dtcm = (region == REGION_DTCM);
assign to_itcm = (region == REGION_ITCM) || (region == REGION_ROM);

// Everybody sees the request, but only one of them sees req = 1.
always_comb
 begin
  o_dtcm_req     = i_req;
  o_itcm_req     = i_req;
  o_bus_req      = i_req;

  o_dtcm_req.req = i_req.req && to_dtcm;
  o_itcm_req.req = i_req.req && to_itcm;
  o_bus_req.req  = i_req.req && !to_dtcm && !to_itcm;
 end

assign o_itcm_rom_sel = (region == REGION_ROM);

always_comb
 begin
  if (to_dtcm)      o_rsp.gnt = i_dtcm_rsp.gnt;
  else if (to_itcm) o_rsp.gnt = i_itcm_rsp.gnt;
  else              o_rsp.gnt = i_bus_rsp.gnt;

  if (i_dtcm_rsp.rvalid)
   begin
    o_rsp.rvalid = 1'b1;
    o_rsp.rdata  = i_dtcm_rsp.rdata;
    o_rsp.err    = i_dtcm_rsp.err;
   end
  else if (i_itcm_rsp.rvalid)
   begin
    o_rsp.rvalid = 1'b1;
    o_rsp.rdata  = i_itcm_rsp.rdata;
    o_rsp.err    = i_itcm_rsp.err;
   end
  else
   begin
    o_rsp.rvalid = i_bus_rsp.rvalid;
    o_rsp.rdata  = i_bus_rsp.rdata;
    o_rsp.err    = i_bus_rsp.err;
   end
 end

endmodule
