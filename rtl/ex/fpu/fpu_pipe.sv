// -----------------------------------------------------------------------------
// File   : fpu_pipe.sv
// Owner  : Eslam Ashraf
// Brief  : A pipeline register that can be left out
// -----------------------------------------------------------------------------
// The floating-point adder has more places for registers than it needs. More
// registers allow a faster clock and cost more cycles. A parameter decides, after
// synthesis has shown how long the paths are.
// -----------------------------------------------------------------------------

module fpu_pipe
#(
  parameter int unsigned WIDTH  = 32,
  parameter bit          ENABLE = 1'b1  // 0 = only a wire
)
(
  input  logic             i_clk,
  input  logic [WIDTH-1:0] i_data,
  output logic [WIDTH-1:0] o_data
);

generate
  if (ENABLE)
   begin : g_register
    always_ff @(posedge i_clk)
     begin
      o_data <= i_data;
     end
   end
  else
   begin : g_wire
    assign o_data = i_data;
   end
endgenerate

endmodule
