// -----------------------------------------------------------------------------
// File   : mtimer.sv
// Owner  : Eslam Ashraf
// Brief  : The RISC-V machine timer: it interrupts when the time has come
// Spec   : Requirements REQ-IRQ-006
// -----------------------------------------------------------------------------
//   address   register
//   0x0       mtime, lower half       counts up in every clock cycle
//   0x4       mtime, upper half
//   0x8       mtimecmp, lower half    interrupt as long as mtime >= mtimecmp
//   0xC       mtimecmp, upper half
//
// It also counts while the core sleeps, so it can wake the core. After reset,
// mtimecmp is 0xFFFF_FFFF, so nothing happens before software sets it.
// -----------------------------------------------------------------------------

module mtimer
(
  input  logic        i_clk,           // not gated while the core sleeps
  input  logic        i_rst_n,

  output logic        o_irq,

  // Registers, over APB
  input  logic        i_psel,
  input  logic        i_penable,
  input  logic        i_pwrite,
  input  logic [3:0]  i_paddr,
  input  logic [3:0]  i_pstrb,
  input  logic [31:0] i_pwdata,
  output logic [31:0] o_prdata,
  output logic        o_pready
);

logic [63:0] mtime;
logic [63:0] mtimecmp;
logic [63:0] mtime_now;                // after a write in this cycle
logic [63:0] mtimecmp_now;
logic [63:0] mtime_next;
logic        write;
logic [2:0]  lane;                     // first byte lane of the register half

assign write = i_psel && i_penable && i_pwrite;
assign lane  = {i_paddr[2], 2'b00};

always_comb
 begin
  mtime_now    = mtime;
  mtimecmp_now = mtimecmp;

  for (int i = 0; i < 4; i++)
   begin
    if (write && i_pstrb[i])
     begin
      if (i_paddr[3]) mtimecmp_now[8*(lane+i) +: 8] = i_pwdata[8*i +: 8];
      else            mtime_now   [8*(lane+i) +: 8] = i_pwdata[8*i +: 8];
     end
   end
 end

assign mtime_next = mtime_now + 64'd1;

// The compare uses the values of the next cycle. So the interrupt comes straight out of
// a flip-flop, and still in the cycle in which mtime reaches mtimecmp.
always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    mtime    <= 64'd0;
    mtimecmp <= 64'h0000_0000_FFFF_FFFF;
    o_irq    <= 1'b0;
   end
  else
   begin
    mtime    <= mtime_next;
    mtimecmp <= mtimecmp_now;
    o_irq    <= (mtime_next >= mtimecmp_now);
   end
 end

always_comb
 begin
  unique case (i_paddr[3:2])
   2'd0    : o_prdata = mtime[31:0];
   2'd1    : o_prdata = mtime[63:32];
   2'd2    : o_prdata = mtimecmp[31:0];
   default : o_prdata = mtimecmp[63:32];
  endcase
 end

assign o_pready = 1'b1;

endmodule
