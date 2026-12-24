// -----------------------------------------------------------------------------
// File   : tcm_ram.sv
// Owner  : Eslam Ashraf
// Brief  : Memory with error correction: the inside of the ITCM and the DTCM
// Spec   : MEM stage specification, sections 2.2 and 3.10
// -----------------------------------------------------------------------------
// The answer always comes one cycle after the request is taken, also when a wrong bit
// is repaired on the way.
//
// A read is always taken at once, and so is a write of a whole word. But the check bits
// belong to a whole word, so a write of 1, 2 or 3 bytes needs two cycles:
//
//   cycle 1   o_write_gnt = 0   read the word
//   cycle 2   o_write_gnt = 1   repair it, put the new bytes in, write everything back
//
// If the word that was read has two wrong bits, nothing is written, and the answer is
// an error.
// -----------------------------------------------------------------------------

module tcm_ram
  import ecc_pkg::*;
#(
  parameter int unsigned WORDS = 16384
)
(
  input  logic                     i_clk,
  input  logic                     i_rst_n,

  // Request: a read or a write, never both
  input  logic                     i_read,
  input  logic                     i_write,
  input  logic [3:0]               i_be,         // bytes to write
  input  logic [$clog2(WORDS)-1:0] i_addr,       // word number
  input  logic [31:0]              i_wdata,
  output logic                     o_write_gnt,  // a write is taken in this cycle

  // Answer
  output logic                     o_rvalid,
  output logic [31:0]              o_rdata,
  output logic                     o_err,

  // To the safety island, one pulse for each event
  output logic                     o_corrected,  // 1 wrong bit, repaired
  output logic                     o_failed,     // 2 wrong bits
  output logic [$clog2(WORDS)-1:0] o_error_addr
);

logic                     part_write;  // not all four bytes are written
logic                     word_is_read;  // second cycle of a part write
logic                     write;
logic [CODE_BITS-1:0]     code_in;
logic [CODE_BITS-1:0]     code_out;
ecc_result_t              read;
logic [31:0]              merged;
logic                     was_read;    // the memory gives a word in this cycle
logic                     write_failed;
logic [$clog2(WORDS)-1:0] last_addr;

// -----------------------------------------------------------------------------
// Request
// -----------------------------------------------------------------------------

// The grant only looks at the byte enables. i_write comes late, and the whole pipeline
// waits for the grant.
assign o_write_gnt = (i_be == 4'b1111) || word_is_read;
assign part_write  = i_write && (i_be != 4'b1111);
assign write       = i_write && o_write_gnt && !(part_write && read.failed);

always_comb
 begin
  for (int i = 0; i < 4; i++)
   begin
    merged[8*i +: 8] = i_be[i] ? i_wdata[8*i +: 8] : read.data[8*i +: 8];
   end
 end

assign code_in = ecc_encode(merged);

ram_1rw #(.WIDTH(CODE_BITS), .WORDS(WORDS)) u_ram
(
  .i_clk   (i_clk),
  .i_en    (i_read || i_write),
  .i_we    (write),
  .i_addr  (i_addr),
  .i_wdata (code_in),
  .o_rdata (code_out)
);

assign read = ecc_decode(code_out);

// -----------------------------------------------------------------------------
// Answer
// -----------------------------------------------------------------------------

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    word_is_read <= 1'b0;
    o_rvalid     <= 1'b0;
    was_read     <= 1'b0;
    write_failed <= 1'b0;
    last_addr    <= '0;
   end
  else
   begin
    word_is_read <= i_write && !o_write_gnt;
    was_read     <= i_read  || (i_write && !o_write_gnt);
    o_rvalid     <= i_read  || (i_write &&  o_write_gnt);
    write_failed <= part_write && o_write_gnt && read.failed;

    if (i_read || i_write) last_addr <= i_addr;
   end
 end

assign o_rdata      = read.data;
assign o_err        = (was_read && read.failed) || write_failed;

assign o_corrected  = was_read && read.corrected;
assign o_failed     = was_read && read.failed;
assign o_error_addr = last_addr;

endmodule
