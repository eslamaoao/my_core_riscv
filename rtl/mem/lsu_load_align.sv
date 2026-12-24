// -----------------------------------------------------------------------------
// File   : lsu_load_align.sv
// Owner  : Eslam Ashraf
// Brief  : Picks the loaded bytes out of the memory words
// Spec   : MEM stage specification, section 4.4
// -----------------------------------------------------------------------------
//   1. If the load crosses two words, take the wanted bytes of both.
//   2. Turn the word until the first byte is in the lowest place.
//   3. Keep 1, 2 or 4 bytes, and fill the rest with the sign bit or with 0.
// -----------------------------------------------------------------------------

module lsu_load_align
(
  input  logic        i_two_words,
  input  logic [31:0] i_first,         // first word, if there are two
  input  logic [3:0]  i_be_1,          // bytes wanted from it
  input  logic [31:0] i_rdata,         // the only word, or the second one
  input  logic [1:0]  i_offset,
  input  logic [1:0]  i_size,          // 00 byte, 01 half-word, 10 word
  input  logic        i_zero_extend,

  output logic [31:0] o_data
);

logic [31:0] merged;
logic [31:0] turned;

always_comb
 begin
  merged = i_rdata;

  for (int i = 0; i < 4; i++)
   begin
    if (i_two_words && i_be_1[i])
     begin
      merged[8*i +: 8] = i_first[8*i +: 8];
     end
   end
 end

always_comb
 begin
  unique case (i_offset)
   2'd0    : turned =  merged;
   2'd1    : turned = {merged[7:0],  merged[31:8]};
   2'd2    : turned = {merged[15:0], merged[31:16]};
   default : turned = {merged[23:0], merged[31:24]};
  endcase
 end

always_comb
 begin
  unique case (i_size)
   2'b00   : o_data = {{24{turned[7]  && !i_zero_extend}}, turned[7:0]};
   2'b01   : o_data = {{16{turned[15] && !i_zero_extend}}, turned[15:0]};
   default : o_data = turned;
  endcase
 end

endmodule
