// -----------------------------------------------------------------------------
// File   : itcm.sv
// Owner  : Eslam Ashraf
// Brief  : ITCM (fast memory for code) and boot ROM, shared by IF and the LSU
// Spec   : IF stage specification, section 9
// -----------------------------------------------------------------------------
// Both memories sit behind one port, and only one stage can use it in a cycle. The
// load/store unit goes first. IF then gets gnt = 0 and asks again one cycle later.
//
// The load/store unit needs the port to copy a program into the ITCM and to read
// constants from it.
//
// There is no kill input. The answer comes one cycle after the request, so only the answer
// of the same cycle could be dropped, and IF ignores that one anyway.
// -----------------------------------------------------------------------------

module itcm
  import core_pkg::*, memory_map_pkg::*;
#(
  parameter ROM_FILE = "fw/boot/boot_rom.hex"
)
(
  input  logic        i_clk,
  input  logic        i_rst_n,

  // IF
  input  logic        i_if_req,
  input  logic        i_if_rom_sel,    // 1 = boot ROM, 0 = ITCM
  input  logic [31:0] i_if_addr,
  output logic        o_if_gnt,
  output logic        o_if_rvalid,
  output logic [31:0] o_if_rdata,
  output logic        o_if_err,

  // Load/store unit
  input  data_req_t   i_lsu_req,
  input  logic        i_lsu_rom_sel,
  output data_rsp_t   o_lsu_rsp,

  // To the safety island
  output logic        o_ecc_corrected,
  output logic        o_ecc_failed,
  output logic [31:0] o_ecc_addr
);

localparam int unsigned ITCM_WORDS = ITCM_BYTES / 4;
localparam int unsigned ROM_WORDS  = ROM_BYTES / 4;
localparam int unsigned ITCM_BITS  = $clog2(ITCM_WORDS);
localparam int unsigned ROM_BITS   = $clog2(ROM_WORDS);

// -----------------------------------------------------------------------------
// Who uses the port in this cycle?
// -----------------------------------------------------------------------------

logic        read;
logic        write;
logic        rom_sel;
logic [31:0] addr;

assign o_if_gnt = !i_lsu_req.req;

assign read     = i_lsu_req.req ? !i_lsu_req.we  : i_if_req;
assign write    = i_lsu_req.req && i_lsu_req.we;
assign rom_sel  = i_lsu_req.req ? i_lsu_rom_sel  : i_if_rom_sel;
assign addr     = i_lsu_req.req ? i_lsu_req.addr : i_if_addr;

// -----------------------------------------------------------------------------
// The two memories
// -----------------------------------------------------------------------------

logic                 ram_write_gnt;
logic [31:0]          ram_rdata;
logic                 ram_err;
logic [ITCM_BITS-1:0] ram_error_addr;
logic [31:0]          rom_rdata;

tcm_ram #(.WORDS(ITCM_WORDS)) u_ram
(
  .i_clk        (i_clk),
  .i_rst_n      (i_rst_n),
  .i_read       (read  && !rom_sel),
  .i_write      (write && !rom_sel),
  .i_be         (i_lsu_req.be),
  .i_addr       (addr[2 +: ITCM_BITS]),
  .i_wdata      (i_lsu_req.wdata),
  .o_write_gnt  (ram_write_gnt),
  .o_rvalid     (),                    // for_lsu and for_if below also cover the ROM
  .o_rdata      (ram_rdata),
  .o_err        (ram_err),
  .o_corrected  (o_ecc_corrected),
  .o_failed     (o_ecc_failed),
  .o_error_addr (ram_error_addr)
);

boot_rom #(.WORDS(ROM_WORDS), .INIT_FILE(ROM_FILE)) u_rom
(
  .i_clk   (i_clk),
  .i_en    (read && rom_sel),
  .i_addr  (addr[2 +: ROM_BITS]),
  .o_rdata (rom_rdata)
);

assign o_ecc_addr = ITCM_BASE | {{(30-ITCM_BITS){1'b0}}, ram_error_addr, 2'b00};

// -----------------------------------------------------------------------------
// Give the answer to the one who asked
// -----------------------------------------------------------------------------

logic for_lsu;
logic for_if;
logic from_rom;

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    for_lsu  <= 1'b0;
    for_if   <= 1'b0;
    from_rom <= 1'b0;
   end
  else
   begin
    for_lsu  <= i_lsu_req.req && o_lsu_rsp.gnt;
    for_if   <= i_if_req && o_if_gnt;
    from_rom <= rom_sel;
   end
 end

assign o_lsu_rsp.gnt    = !i_lsu_req.we || ram_write_gnt;
assign o_lsu_rsp.rvalid = for_lsu;
assign o_lsu_rsp.rdata  = from_rom ? rom_rdata : ram_rdata;
assign o_lsu_rsp.err    = ram_err && !from_rom;

assign o_if_rvalid      = for_if;
assign o_if_rdata       = from_rom ? rom_rdata : ram_rdata;
assign o_if_err         = ram_err && !from_rom;

endmodule
