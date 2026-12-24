// -----------------------------------------------------------------------------
// File   : ram_1rw.sv
// Owner  : Eslam Ashraf
// Brief  : Memory with one port: one read or one write per cycle
// -----------------------------------------------------------------------------
// The data of a read comes one cycle after its address, as in every real SRAM.
//
// An FPGA tool builds this from block RAM. For a chip, replace the inside of this
// module with the memory macro of the process. Nothing else has to change.
// -----------------------------------------------------------------------------

module ram_1rw
#(
  parameter int unsigned WIDTH = 32,
  parameter int unsigned WORDS = 1024
)
(
  input  logic                     i_clk,
  input  logic                     i_en,       // use the memory in this cycle
  input  logic                     i_we,       // 1 = write, 0 = read
  input  logic [$clog2(WORDS)-1:0] i_addr,
  input  logic [WIDTH-1:0]         i_wdata,
  output logic [WIDTH-1:0]         o_rdata     // data of the last read
);

logic [WIDTH-1:0] mem [0:WORDS-1];

always_ff @(posedge i_clk)
 begin
  if (i_en)
   begin
    if (i_we)
     begin
      mem[i_addr] <= i_wdata;
     end
    else
     begin
      o_rdata <= mem[i_addr];
     end
   end
 end

endmodule
