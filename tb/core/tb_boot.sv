// -----------------------------------------------------------------------------
// File   : tb_boot.sv
// Owner  : Eslam Ashraf
// Brief  : From reset to the first program: boot ROM, copy from flash, start
// Spec   : Requirements REQ-BOOT-001 to 003
// -----------------------------------------------------------------------------
// This test uses the boot ROM file as the FPGA does, and nothing is set from outside.
// The flash holds fw/boot/image_example.s. When its program runs, it switches LEDs on
// and writes "OK" to the UART.
//
// A real flash needs about 48 cycles for one word over the bus. That is more than the 16
// cycles after which the bridge gives up (MEM spec 2.4), so this test also shows what
// happens with both values.
// -----------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_boot;

logic        clk   = 1'b0;
logic        rst_n = 1'b0;
int          errors = 0;

always #5 clk = !clk;

// Two complete systems. Only the time limit of the bridge is different.
generate
  for (genvar g = 0; g < 2; g++)
   begin : g_system
    localparam int TIMEOUT = (g == 0) ? 64 : 16;

    logic        refill_req;
    logic [31:0] refill_addr;
    logic        refill_gnt;
    logic        refill_rvalid;
    logic [31:0] refill_rdata;
    logic [31:0] haddr;
    logic [1:0]  htrans;
    logic        hwrite;
    logic [2:0]  hsize;
    logic [31:0] hwdata;
    logic [31:0] hrdata;
    logic        hready;
    logic        hresp;
    logic        sleeps;

    rv_rt_top #(.BUS_TIMEOUT(TIMEOUT)) dut
    (
      .i_clk                (clk),
      .i_rst_n              (rst_n),
      .i_boot_addr          (32'h0001_0000),
      .i_mtvec_addr         (32'h0001_0000),
      .i_hart_id            (32'd0),
      .i_irq_lines          (64'd0),
      .o_refill_req         (refill_req),
      .o_refill_addr        (refill_addr),
      .i_refill_gnt         (refill_gnt),
      .i_refill_rvalid      (refill_rvalid),
      .i_refill_rdata       (refill_rdata),
      .i_refill_err         (1'b0),
      .o_haddr              (haddr),
      .o_htrans             (htrans),
      .o_hwrite             (hwrite),
      .o_hsize              (hsize),
      .o_hburst             (),
      .o_hprot              (),
      .o_hmastlock          (),
      .o_hwdata             (hwdata),
      .i_hrdata             (hrdata),
      .i_hready             (hready),
      .i_hresp              (hresp),
      .i_psel_clic          (1'b0),
      .i_psel_timer         (1'b0),
      .i_penable            (1'b0),
      .i_pwrite             (1'b0),
      .i_paddr              (8'd0),
      .i_pstrb              (4'd0),
      .i_pwdata             (32'd0),
      .o_prdata             (),
      .o_pready             (),
      .o_itcm_ecc_corrected (),
      .o_itcm_ecc_failed    (),
      .o_itcm_ecc_addr      (),
      .o_dtcm_ecc_corrected (),
      .o_dtcm_ecc_failed    (),
      .o_dtcm_ecc_addr      (),
      .o_core_sleep         (sleeps)
    );

    tb_bus_model #(.BUS_TIMEOUT(TIMEOUT)) bus
    (
      .i_clk           (clk),
      .i_rst_n         (rst_n),
      .i_haddr         (haddr),
      .i_htrans        (htrans),
      .i_hwrite        (hwrite),
      .i_hsize         (hsize),
      .i_hwdata        (hwdata),
      .o_hrdata        (hrdata),
      .o_hready        (hready),
      .o_hresp         (hresp),
      .o_psel_clic     (),
      .o_psel_timer    (),
      .o_penable       (),
      .o_pwrite        (),
      .o_paddr         (),
      .o_pstrb         (),
      .o_pwdata        (),
      .i_prdata        (32'd0),
      .i_refill_req    (refill_req),
      .i_refill_addr   (refill_addr),
      .o_refill_gnt    (refill_gnt),
      .o_refill_rvalid (refill_rvalid),
      .o_refill_rdata  (refill_rdata)
    );
   end
endgenerate

task automatic check (input logic ok, input string what);
 if (ok !== 1'b1)
  begin
   errors++;
   $display("ERROR  %s", what);
  end
endtask

initial
 begin
  logic [31:0] image [0:63];
  int          cycles;

  for (int i = 0; i < 64; i++) image[i] = 32'd0;
  $readmemh("build/sim/flash.hex", image);
  for (int i = 0; i < 64; i++)
   begin
    g_system[0].bus.mem[32'h6000_0000 + 4*i] = image[i];
    g_system[1].bus.mem[32'h6000_0000 + 4*i] = image[i];
   end
  g_system[0].bus.flash_wait = 48;
  g_system[1].bus.flash_wait = 48;

  repeat (3) @(posedge clk);
  #1 rst_n = 1'b1;

  // Writing every word of the two memories takes most of the time.
  cycles = 0;
  while ((g_system[0].bus.uart_text != "OK") && (cycles < 150000))
   begin
    @(posedge clk);
    cycles++;
   end

  $display("tb_boot: the program from the flash runs after %0d cycles: LEDs %h, UART \"%s\"",
           cycles, g_system[0].bus.led, g_system[0].bus.uart_text);
  check(g_system[0].bus.led == 8'h5A,       "the program from the flash runs");
  check(g_system[0].bus.uart_text == "OK",  "it writes to the UART");
  check(!g_system[0].sleeps,                "the core is awake");

  // With the limit of the spec, the first load from the flash fails. The boot code
  // notices it and stops.
  check(g_system[1].bus.led == 8'h00,       "limit 16: the program does not run");
  check(g_system[1].sleeps,                 "limit 16: the boot code has stopped");

  $display("tb_boot: %s, %0d errors", (errors == 0) ? "PASSED" : "FAILED", errors);
  $finish;
 end

endmodule
