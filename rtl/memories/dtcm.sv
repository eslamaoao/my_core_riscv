// -----------------------------------------------------------------------------
// File   : dtcm.sv
// Owner  : Eslam Ashraf
// Brief  : DTCM: private data memory of the core, 64 KB, always 1 cycle
// Spec   : MEM stage specification, sections 2.2 and 2.5
// -----------------------------------------------------------------------------
// Only the load/store unit can reach it. Nobody else can make the core wait, and that
// is why code that keeps its data here always needs the same time.
// -----------------------------------------------------------------------------

module dtcm
  import core_pkg::*, memory_map_pkg::*;
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  input  data_req_t   i_req,
  output data_rsp_t   o_rsp,

  // To the safety island
  output logic        o_ecc_corrected,
  output logic        o_ecc_failed,
  output logic [31:0] o_ecc_addr
);

localparam int unsigned WORDS     = DTCM_BYTES / 4;
localparam int unsigned ADDR_BITS = $clog2(WORDS);

logic                 write_gnt;
logic [ADDR_BITS-1:0] error_addr;

tcm_ram #(.WORDS(WORDS)) u_ram
(
  .i_clk        (i_clk),
  .i_rst_n      (i_rst_n),
  .i_read       (i_req.req && !i_req.we),
  .i_write      (i_req.req &&  i_req.we),
  .i_be         (i_req.be),
  .i_addr       (i_req.addr[2 +: ADDR_BITS]),
  .i_wdata      (i_req.wdata),
  .o_write_gnt  (write_gnt),
  .o_rvalid     (o_rsp.rvalid),
  .o_rdata      (o_rsp.rdata),
  .o_err        (o_rsp.err),
  .o_corrected  (o_ecc_corrected),
  .o_failed     (o_ecc_failed),
  .o_error_addr (error_addr)
);

assign o_rsp.gnt  = !i_req.we || write_gnt;
assign o_ecc_addr = DTCM_BASE | {{(30-ADDR_BITS){1'b0}}, error_addr, 2'b00};

endmodule
