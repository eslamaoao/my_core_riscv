// -----------------------------------------------------------------------------
// File   : fpu_normalizer.sv
// Owner  : Eslam Ashraf
// Brief  : Moves the first 1 of a number to the top bit, and tells how far
// -----------------------------------------------------------------------------
// It works like a binary search. If the upper half is empty, move everything up
// by half the width. Then do the same with a quarter, an eighth, and so on.
//
//   0000 0110    upper 4 empty: move by 4    0110 0000    count = 4
//   0110 0000    upper 2 not empty           0110 0000    count = 4
//   0110 0000    upper 1 empty: move by 1    1100 0000    count = 5
// -----------------------------------------------------------------------------

module fpu_normalizer
#(
  parameter int unsigned WIDTH = 24
)
(
  input  logic [WIDTH-1:0]         i_data,
  output logic [WIDTH-1:0]         o_data,     // the top bit is 1, unless i_data is 0
  output logic [$clog2(WIDTH)-1:0] o_count     // number of zeros before the first 1
);

localparam int unsigned STEPS = $clog2(WIDTH);

logic [WIDTH-1:0] data [STEPS:0];      // data[n] = still to move by less than 2^n

assign data[STEPS] = i_data;

generate
  for (genvar n = STEPS-1; n >= 0; n--)
   begin : g_step
    localparam int unsigned MOVE = 1 << n;

    assign o_count[n] = (data[n+1][WIDTH-1 -: MOVE] == '0);
    assign data[n]    = o_count[n] ? (data[n+1] << MOVE) : data[n+1];
   end
endgenerate

assign o_data = data[0];

endmodule
