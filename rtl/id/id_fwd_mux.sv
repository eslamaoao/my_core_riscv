// -----------------------------------------------------------------------------
// File   : id_fwd_mux.sv
// Owner  : Eslam Ashraf
// Brief  : Forwarding mux: finds the newest value of one source register
// Spec   : ID stage specification, section 7.4
// -----------------------------------------------------------------------------
// The register file can be out of date: an older instruction may have computed
// a new value and not written it yet. This mux compares the source register with
// the destination of the older instructions in EX, MEM and WB, and takes the
// newest match.
//
//   add x5, x1, x2      in EX : has the new x5, not written yet
//   sub x6, x5, x3      in ID : takes x5 from EX, not from the register file
//
// ID has three of these muxes, one each for rs1, rs2 and rs3.
// -----------------------------------------------------------------------------

module id_fwd_mux
  import id_pkg::*;
(
  input  logic        i_uses_rs,       // the instruction reads this register
  input  logic [4:0]  i_rs,            // register number
  input  logic [31:0] i_rf_data,       // value in the register file

  // Older instructions, newest first
  input  fwd_src_t    i_ex,
  input  fwd_src_t    i_mem,
  input  fwd_src_t    i_wb,

  output logic [31:0] o_data           // newest value of the register
);

logic can_forward;
logic hit_ex;
logic hit_mem;
logic hit_wb;

// x0 is always 0, so it is never forwarded.
assign can_forward = i_uses_rs && (i_rs != 5'd0);

assign hit_ex      = can_forward && i_ex.we  && (i_ex.rd  == i_rs);
assign hit_mem     = can_forward && i_mem.we && (i_mem.rd == i_rs);
assign hit_wb      = can_forward && i_wb.we  && (i_wb.rd  == i_rs);

// The order matters: if two older instructions write the same register, the one
// closest to ID is the newest.
always_comb
 begin
  if (hit_ex)
   begin
    o_data = i_ex.data;
   end
  else if (hit_mem)
   begin
    o_data = i_mem.data;
   end
  else if (hit_wb)
   begin
    o_data = i_wb.data;
   end
  else
   begin
    o_data = i_rf_data;
   end
 end

endmodule
