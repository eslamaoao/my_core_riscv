// -----------------------------------------------------------------------------
// File   : ecc_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Error-correcting code of the memories: repairs 1 wrong bit, finds 2
// Spec   : MEM stage specification, section 2.2
// -----------------------------------------------------------------------------
// Each 32-bit word is stored with 7 check bits (SECDED 39/32, a Hsiao code).
// A check bit is the parity of about half of the data bits. Each data bit is in
// three check bits, and no two data bits are in the same three.
//
// After a read, the check bits are calculated again and compared. The difference
// (the syndrome) tells what happened:
//
//   0 bits differ              no error
//   1 or 3 bits differ         one wrong bit: the pattern says which one
//   2, 4 or 6 bits differ      two wrong bits: cannot be repaired
//
// tb/common/tb_ecc.sv tries every 1-bit and every 2-bit error.
// -----------------------------------------------------------------------------

package ecc_pkg;

localparam int unsigned CHECK_BITS = 7;
localparam int unsigned CODE_BITS  = 32 + CHECK_BITS;

// The data bits that belong to each check bit
localparam logic [CHECK_BITS-1:0] [31:0] PARITY_OF =
{
  32'hDA69_1A44,                    // check bit 6
  32'hB554_9522,                    // check bit 5
  32'h6CB2_4C91,                    // check bit 4
  32'hE38E_2388,                    // check bit 3
  32'h1F81_E078,                    // check bit 2
  32'h007F_E007,                    // check bit 1
  32'h0000_1FFF                     // check bit 0
};

typedef struct packed
{
  logic [31:0] data;                 // repaired data
  logic        corrected;            // 1 wrong bit, repaired
  logic        failed;               // 2 wrong bits, data is not usable
} ecc_result_t;

function automatic logic [CHECK_BITS-1:0] check_bits(input logic [31:0] data);
  for (int i = 0; i < CHECK_BITS; i++)
   begin
    check_bits[i] = ^(data & PARITY_OF[i]);
   end
endfunction

// Data to stored word: {check bits, data}
function automatic logic [CODE_BITS-1:0] ecc_encode(input logic [31:0] data);
  ecc_encode = {check_bits(data), data};
endfunction

// Stored word to data
function automatic ecc_result_t ecc_decode(input logic [CODE_BITS-1:0] code);
  logic [CHECK_BITS-1:0] syndrome;
  logic [CHECK_BITS-1:0] pattern;    // syndrome that one wrong data bit gives

  syndrome = check_bits(code[31:0]) ^ code[CODE_BITS-1:32];

  for (int b = 0; b < 32; b++)
   begin
    for (int i = 0; i < CHECK_BITS; i++)
     begin
      pattern[i] = PARITY_OF[i][b];
     end
    ecc_decode.data[b] = code[b] ^ (syndrome == pattern);
   end

  // One wrong bit always gives an odd number of 1s, two an even number.
  ecc_decode.corrected = ^syndrome;
  ecc_decode.failed    = (syndrome != '0) && !(^syndrome);
endfunction

endpackage
