// -----------------------------------------------------------------------------
// File   : lsu_split.sv
// Owner  : Eslam Ashraf
// Brief  : Which words does the access touch, and is it allowed?
// Spec   : MEM stage specification, sections 4.2, 7.1 and 7.2
// -----------------------------------------------------------------------------
// Memory gives whole words. An access that crosses the end of a word needs two:
//
//   lw x5, 2(x0)          word 0            word 1
//                     | b3 b2 b1 b0 |   | b3 b2 b1 b0 |
//                       ^^ ^^                   ^^ ^^
//                       part 1: be = 1100       part 2: be = 0011
//
// All rules are checked here, before anything is sent. So a forbidden access never
// reaches a memory or a device, and a store is never half done because of a rule.
// -----------------------------------------------------------------------------

module lsu_split
  import core_pkg::*, memory_map_pkg::*;
(
  input  lsu_req_t    i_req,

  // Protection
  input  priv_mode_e  i_priv_mode,     // mode in which the access is checked
  input  pmp_t        i_pmp,

  // The one or two words
  output logic        o_two_words,
  output logic [31:0] o_addr_1,
  output logic [3:0]  o_be_1,          // byte enables
  output logic [31:0] o_addr_2,
  output logic [3:0]  o_be_2,

  output exc_t        o_exc            // valid = 1: not allowed, send nothing
);

logic [1:0] offset;
logic [3:0] be_size;                   // byte enables without the offset
logic [7:0] be_both;
logic       misaligned;
region_e    region_1;
region_e    region_2;
logic       pmp_ok_1;
logic       pmp_ok_2;
logic       read_only;
logic       atomic_ok;                 // atomics work in this memory
logic       fault_1;                   // the first word is the problem
logic       fault_2;                   // the second word is the problem

// -----------------------------------------------------------------------------
// 1. One or two words
// -----------------------------------------------------------------------------

assign offset = i_req.addr[1:0];

always_comb
 begin
  unique case (i_req.size)
   2'b00   :
    begin
     be_size    = 4'b0001;
     misaligned = 1'b0;
    end
   2'b01   :
    begin
     be_size    = 4'b0011;
     misaligned = offset[0];
    end
   default :
    begin
     be_size    = 4'b1111;
     misaligned = (offset != 2'b00);
    end
  endcase
 end

assign be_both     = {4'b0000, be_size} << offset;

assign o_be_1      = be_both[3:0];
assign o_be_2      = be_both[7:4];
assign o_two_words = (o_be_2 != 4'b0000) && !i_req.atomic;

assign o_addr_1    = {i_req.addr[31:2], 2'b00};
assign o_addr_2    = {i_req.addr[31:2] + 30'd1, 2'b00};

// -----------------------------------------------------------------------------
// 2. Region rules: is there a memory, and can it do this?
// -----------------------------------------------------------------------------

assign region_1  = region_of(o_addr_1);
assign region_2  = region_of(o_addr_2);
assign read_only = (region_1 == REGION_ROM)  || (region_1 == REGION_FLASH);
assign atomic_ok = (region_1 == REGION_DTCM) || (region_1 == REGION_SRAM);

// -----------------------------------------------------------------------------
// 3. Memory protection, for both words
// -----------------------------------------------------------------------------

pmp_checker u_pmp_1
(
  .i_addr      (o_addr_1),
  .i_priv_mode (i_priv_mode),
  .i_pmp       (i_pmp),
  .i_read      (i_req.read),
  .i_write     (i_req.write),
  .i_exec      (1'b0),
  .o_allow     (pmp_ok_1)
);

pmp_checker u_pmp_2
(
  .i_addr      (o_addr_2),
  .i_priv_mode (i_priv_mode),
  .i_pmp       (i_pmp),
  .i_read      (i_req.read),
  .i_write     (i_req.write),
  .i_exec      (1'b0),
  .o_allow     (pmp_ok_2)
);

// -----------------------------------------------------------------------------
// 4. The exception, most important reason first
// -----------------------------------------------------------------------------

always_comb
 begin
  fault_1 = 1'b0;
  fault_2 = 1'b0;

  if (region_1 == REGION_NONE)                            fault_1 = 1'b1;
  else if (o_two_words && (region_2 == REGION_NONE))      fault_2 = 1'b1;
  else if (o_two_words && (region_2 != region_1))         fault_1 = 1'b1;
  else if ((region_1 == REGION_PERIPH) && misaligned)     fault_1 = 1'b1;
  else if (i_req.write && read_only)                      fault_1 = 1'b1;
  else if (i_req.atomic && !atomic_ok)                    fault_1 = 1'b1;
  else if (!pmp_ok_1)                                     fault_1 = 1'b1;
  else if (o_two_words && !pmp_ok_2)                      fault_2 = 1'b1;
 end

always_comb
 begin
  o_exc = NO_EXCEPTION;

  if (i_req.valid && i_req.atomic && misaligned)
   begin
    o_exc.valid = 1'b1;
    o_exc.cause = i_req.write ? EXC_STORE_MISALIGNED : EXC_LOAD_MISALIGNED;
    o_exc.tval  = i_req.addr;
   end
  else if (i_req.valid && (fault_1 || fault_2))
   begin
    o_exc.valid = 1'b1;
    o_exc.cause = i_req.write ? EXC_STORE_ACCESS_FAULT : EXC_LOAD_ACCESS_FAULT;
    o_exc.tval  = fault_2 ? o_addr_2 : i_req.addr;
   end
 end

endmodule
