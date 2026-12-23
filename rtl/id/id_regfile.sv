// -----------------------------------------------------------------------------
// File   : id_regfile.sv
// Owner  : Eslam Ashraf
// Brief  : Register file: 31 registers of 32 bits, 3 read ports, 1 write port
// Spec   : ID stage specification, sections 7.1 to 7.3
// -----------------------------------------------------------------------------
// - x0 has no storage: reading it gives 0 and writing it does nothing.
// - The write happens on the clock edge at the end of WB. A read in that same
//   cycle still gives the old value; id_fwd_mux.sv then takes the new one from
//   WB.
// - The registers have no reset, so x1 to x31 are unknown until software writes
//   them.
// -----------------------------------------------------------------------------

module id_regfile
(
  input  logic        i_clk,

  // Write port, from WB
  input  logic        i_we,
  input  logic [4:0]  i_waddr,
  input  logic [31:0] i_wdata,

  // Read ports: a = rs1, b = rs2, c = rs3
  input  logic [4:0]  i_raddr_a,
  input  logic [4:0]  i_raddr_b,
  input  logic [4:0]  i_raddr_c,
  output logic [31:0] o_rdata_a,
  output logic [31:0] o_rdata_b,
  output logic [31:0] o_rdata_c
);

logic [31:0] regs [1:31];              // x1 to x31

always_ff @(posedge i_clk)
 begin
  if (i_we && (i_waddr != 5'd0))
   begin
    regs[i_waddr] <= i_wdata;
   end
 end

always_comb
 begin
  o_rdata_a = 32'b0;                   // for x0
  o_rdata_b = 32'b0;
  o_rdata_c = 32'b0;

  if (i_raddr_a != 5'd0) o_rdata_a = regs[i_raddr_a];
  if (i_raddr_b != 5'd0) o_rdata_b = regs[i_raddr_b];
  if (i_raddr_c != 5'd0) o_rdata_c = regs[i_raddr_c];
 end

endmodule
