// -----------------------------------------------------------------------------
// File   : csr_file.sv
// Owner  : Eslam Ashraf
// Brief  : Control and status registers
// Spec   : WB stage specification, sections 2.1, 2.2 and 2.4
// -----------------------------------------------------------------------------
// A CSR instruction reads the old value and writes the new one in the same cycle,
// while it is in EX. ID has already checked that the CSR exists and that the
// program may use it, so an address that is not in the lists below cannot come.
//
// Values that this core does not support are changed silently to one that it
// does, for example a privilege mode that does not exist. RISC-V allows this.
//
// Contents
//   1. Read
//   2. New value
//   3. mstatus, privilege mode and trap registers
//   4. Floating-point flags and rounding mode
//   5. Counters
//   6. Memory protection
// -----------------------------------------------------------------------------

module csr_file
  import core_pkg::*, wb_pkg::*;
(
  input  logic         i_clk,
  input  logic         i_rst_n,

  // Fixed values from outside
  input  logic [31:0]  i_hart_id,
  input  logic [31:0]  i_mtvec_reset,  // trap handler address after reset

  // CSR instruction in EX
  input  csr_req_t     i_req,
  output logic [31:0]  o_rdata,        // old value, in the same cycle
  input  fflags_t      i_fflags,
  input  logic         i_fflags_we,

  // Trap unit
  input  trap_update_t i_update,
  output trap_csrs_t   o_trap_csrs,
  input  irq_t         i_irq,          // for mnxti

  // For the counters
  input  logic         i_retire,       // an instruction finishes in this cycle
  input  logic         i_core_sleep,   // the core sleeps: nothing is counted

  // Used in the other stages
  output priv_mode_e   o_priv_mode,
  output logic [2:0]   o_frm,
  output logic         o_mstatus_tw,
  output logic [2:0]   o_mcounteren,
  output logic         o_mprv,
  output priv_mode_e   o_mpp,
  output pmp_t         o_pmp
);

// mstatus
logic        mie;                      // interrupts on
logic        mpie;                     // MIE before the trap
priv_mode_e  mpp;                      // privilege mode before the trap
logic        mprv;                     // loads and stores use the rights of MPP
logic        tw;                       // WFI in user mode is illegal

// Trap registers
priv_mode_e  priv_mode;
logic [31:6] mtvec;
logic [31:6] mtvt;
logic [31:0] mscratch;
logic [31:1] mepc;
logic [31:0] mtval;
logic        cause_is_irq;             // mcause
logic [11:0] cause_code;
logic [7:0]  previous_level;           // interrupt level before the trap (mcause.mpil)
logic [7:0]  active_level;             // mintstatus.mil
logic [7:0]  mintthresh;

// Floating point
fflags_t     fflags;
logic [2:0]  frm;

// Counters
logic [63:0] mcycle;
logic [63:0] minstret;
logic [3:0]  mcountinhibit;            // 1 = stopped. Bit 0: mcycle, bit 2: minstret
logic [2:0]  mcounteren;

// Memory protection
pmp_t        pmp;

logic [31:0] old_value;                // of every register except mnxti
logic [31:0] new_value;
logic        we;
logic [11:0] addr;

assign addr = i_req.addr;
assign we   = i_req.we;

// =============================================================================
// 1. Read
// =============================================================================

logic [31:0] mstatus_value;
logic [31:0] mcause_value;
logic [31:0] mnxti_value;
logic [7:0]  mnxti_threshold;

always_comb
 begin
  mstatus_value        = 32'd0;
  mstatus_value[3]     = mie;
  mstatus_value[7]     = mpie;
  mstatus_value[12:11] = mpp;
  mstatus_value[17]    = mprv;
  mstatus_value[21]    = tw;
 end

// With the CLIC, mcause also shows the state before the trap.
assign mcause_value = {cause_is_irq, 1'b0, mpp, mpie, 3'b000, previous_level, 4'b0000, cause_code};

// mnxti: is there another interrupt that software can handle right away, without
// leaving the handler? Gives its place in the handler table, or 0. Writing mnxti
// does nothing in this version.
assign mnxti_threshold = (previous_level > mintthresh) ? previous_level : mintthresh;
assign mnxti_value     = (i_irq.valid && !i_irq.shv && (i_irq.level > mnxti_threshold))
                       ? ({mtvt, 6'd0} + {24'd0, i_irq.id, 2'b00}) : 32'd0;

always_comb
 begin
  unique case (addr)
   CSR_FFLAGS                 : old_value = {27'd0, fflags};
   CSR_FRM                    : old_value = {29'd0, frm};
   CSR_FCSR                   : old_value = {24'd0, frm, fflags};

   CSR_MSTATUS                : old_value = mstatus_value;
   CSR_MISA                   : old_value = 32'h4010_1105;                     // RV32 A C I M U
   CSR_MTVEC                  : old_value = {mtvec, 6'b000011};                // CLIC mode
   CSR_MTVT                   : old_value = {mtvt,  6'b000000};
   CSR_MCOUNTEREN             : old_value = {29'd0, mcounteren};
   CSR_MCOUNTINHIBIT          : old_value = {28'd0, mcountinhibit};
   CSR_MSCRATCH               : old_value = mscratch;
   CSR_MEPC                   : old_value = {mepc, 1'b0};
   CSR_MCAUSE                 : old_value = mcause_value;
   CSR_MTVAL                  : old_value = mtval;
   CSR_MINTTHRESH             : old_value = {24'd0, mintthresh};
   CSR_MINTSTATUS             : old_value = {active_level, 24'd0};

   CSR_MCYCLE,    CSR_CYCLE    : old_value = mcycle[31:0];
   CSR_MCYCLEH,   CSR_CYCLEH   : old_value = mcycle[63:32];
   CSR_MINSTRET,  CSR_INSTRET  : old_value = minstret[31:0];
   CSR_MINSTRETH, CSR_INSTRETH : old_value = minstret[63:32];

   CSR_PMPCFG0                : old_value = pmp.cfg[3:0];
   CSR_PMPCFG1                : old_value = pmp.cfg[7:4];
   CSR_PMPADDR0               : old_value = pmp.addr[0];
   CSR_PMPADDR1               : old_value = pmp.addr[1];
   CSR_PMPADDR2               : old_value = pmp.addr[2];
   CSR_PMPADDR3               : old_value = pmp.addr[3];
   CSR_PMPADDR4               : old_value = pmp.addr[4];
   CSR_PMPADDR5               : old_value = pmp.addr[5];
   CSR_PMPADDR6               : old_value = pmp.addr[6];
   CSR_PMPADDR7               : old_value = pmp.addr[7];

   CSR_MHARTID                : old_value = i_hart_id;

   // mie and mip are empty in CLIC mode. The ID registers are not assigned yet.
   default                    : old_value = 32'd0;
  endcase
 end

// mnxti comes much later in the cycle than the others: it waits for the whole search in the
// interrupt controller. It joins at the end, and no new value depends on it.
assign o_rdata = (addr == CSR_MNXTI) ? mnxti_value : old_value;

// =============================================================================
// 2. New value
// =============================================================================

always_comb
 begin
  unique case (i_req.op)
   CSR_OP_SET   : new_value = old_value |  i_req.wdata;
   CSR_OP_CLEAR : new_value = old_value & ~i_req.wdata;
   default      : new_value = i_req.wdata;
  endcase
 end

// =============================================================================
// 3. mstatus, privilege mode and trap registers
// =============================================================================
// A trap and a CSR write never come in the same cycle: when an older instruction
// traps, the controller blocks the write (ex_kill).

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    priv_mode      <= PRIV_M;
    mie            <= 1'b0;
    mpie           <= 1'b0;
    mpp            <= PRIV_M;
    mprv           <= 1'b0;
    tw             <= 1'b0;
    mepc           <= '0;
    mtval          <= '0;
    cause_is_irq   <= 1'b0;
    cause_code     <= '0;
    previous_level <= '0;
    active_level   <= '0;
   end
  else if (i_update.enter)
   begin
    // Save the old state, then go to machine mode with interrupts off
    priv_mode      <= PRIV_M;
    mpp            <= priv_mode;
    mpie           <= mie;
    mie            <= 1'b0;
    mepc           <= i_update.epc[31:1];
    cause_is_irq   <= i_update.is_irq;
    cause_code     <= i_update.cause;
    previous_level <= active_level;

    if (i_update.is_irq) active_level <= i_update.level;
    else                 mtval        <= i_update.tval;
   end
  else if (i_update.leave)
   begin
    // MRET: back to the state before the trap
    priv_mode      <= mpp;
    mpp            <= PRIV_U;
    mie            <= mpie;
    mpie           <= 1'b1;
    active_level   <= previous_level;

    if (mpp != PRIV_M) mprv <= 1'b0;
   end
  else if (we)
   begin
    case (addr)
     CSR_MSTATUS :
      begin
       mie  <= new_value[3];
       mpie <= new_value[7];
       mprv <= new_value[17];
       tw   <= new_value[21];

       if (new_value[12:11] == PRIV_M)      mpp <= PRIV_M;
       else if (new_value[12:11] == PRIV_U) mpp <= PRIV_U;
      end
     CSR_MEPC  : mepc  <= new_value[31:1];
     CSR_MTVAL : mtval <= new_value;
     CSR_MCAUSE :
      begin
       cause_is_irq   <= new_value[31];
       mpp            <= (new_value[29:28] == PRIV_M) ? PRIV_M : PRIV_U;
       mpie           <= new_value[27];
       previous_level <= new_value[23:16];
       cause_code     <= new_value[11:0];
      end
     default : ;
    endcase
   end
 end

// The reset value of mtvec comes from outside, so it is not a constant. It is loaded
// with the clock while the reset is active. An asynchronous load would need latches.
always_ff @(posedge i_clk)
 begin
  if (!i_rst_n)
   begin
    mtvec <= i_mtvec_reset[31:6];
   end
  else if (we && (addr == CSR_MTVEC))
   begin
    mtvec <= new_value[31:6];
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    mtvt       <= '0;
    mscratch   <= '0;
    mintthresh <= '0;
   end
  else if (we)
   begin
    case (addr)
     CSR_MTVT       : mtvt       <= new_value[31:6];
     CSR_MSCRATCH   : mscratch   <= new_value;
     CSR_MINTTHRESH : mintthresh <= new_value[7:0];
     default        : ;
    endcase
   end
 end

// =============================================================================
// 4. Floating-point flags and rounding mode
// =============================================================================
// Flags stay 1 until software clears them.

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    fflags <= '0;
    frm    <= '0;
   end
  else if (i_fflags_we)
   begin
    fflags <= fflags | i_fflags;
   end
  else if (we)
   begin
    case (addr)
     CSR_FFLAGS : fflags <= new_value[4:0];
     CSR_FRM    : frm    <= new_value[2:0];
     CSR_FCSR   : {frm, fflags} <= new_value[7:0];
     default    : ;
    endcase
   end
 end

// =============================================================================
// 5. Counters
// =============================================================================
// They are stopped after reset, until software starts them.

logic [63:0] mcycle_next;
logic [63:0] minstret_next;

always_comb
 begin
  mcycle_next   = mcycle   + {63'd0, !mcountinhibit[0] && !i_core_sleep};
  minstret_next = minstret + {63'd0, !mcountinhibit[2] && i_retire};

  if (we && (addr == CSR_MCYCLE))    mcycle_next[31:0]    = new_value;
  if (we && (addr == CSR_MCYCLEH))   mcycle_next[63:32]   = new_value;
  if (we && (addr == CSR_MINSTRET))  minstret_next[31:0]  = new_value;
  if (we && (addr == CSR_MINSTRETH)) minstret_next[63:32] = new_value;
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    mcycle        <= '0;
    minstret      <= '0;
    mcountinhibit <= 4'hD;             // the reset value of CV32E40P
    mcounteren    <= '0;
   end
  else
   begin
    mcycle        <= mcycle_next;
    minstret      <= minstret_next;

    if (we && (addr == CSR_MCOUNTINHIBIT)) mcountinhibit <= {1'b0, new_value[2], 1'b0, new_value[0]};
    if (we && (addr == CSR_MCOUNTEREN))    mcounteren    <= {new_value[2], 1'b0, new_value[0]};
   end
 end

// =============================================================================
// 6. Memory protection
// =============================================================================
// A locked region cannot be changed until the next reset. If it uses the address of
// the region before it as its start (TOR), that address is locked too.

logic [7:0] cfg_locked;
logic [7:0] addr_locked;

always_comb
 begin
  for (int i = 0; i < PMP_REGIONS; i++)
   begin
    cfg_locked[i]  = pmp.cfg[i].lock;
    addr_locked[i] = pmp.cfg[i].lock;

    if ((i < PMP_REGIONS-1) && pmp.cfg[(i+1) % PMP_REGIONS].lock &&
        (pmp.cfg[(i+1) % PMP_REGIONS].mode == PMP_TOR))
     begin
      addr_locked[i] = 1'b1;
     end
   end
 end

always_ff @(posedge i_clk or negedge i_rst_n)
 begin
  if (!i_rst_n)
   begin
    pmp <= '0;                         // all regions off
   end
  else if (we)
   begin
    for (int i = 0; i < PMP_REGIONS; i++)
     begin
      if ((addr == ((i < 4) ? CSR_PMPCFG0 : CSR_PMPCFG1)) && !cfg_locked[i])
       begin
        pmp.cfg[i] <= new_value[8*(i%4) +: 8] & 8'h9F;     // bits 6:5 are always 0
       end

      if ((addr == CSR_PMPADDR0 + 12'(i)) && !addr_locked[i])
       begin
        pmp.addr[i] <= new_value;
       end
     end
   end
 end

// =============================================================================
// Outputs
// =============================================================================

assign o_trap_csrs.mie          = mie;
assign o_trap_csrs.mtvec        = {mtvec, 6'd0};
assign o_trap_csrs.mtvt         = {mtvt,  6'd0};
assign o_trap_csrs.mepc         = {mepc,  1'b0};
assign o_trap_csrs.mintthresh   = mintthresh;
assign o_trap_csrs.active_level = active_level;

assign o_priv_mode  = priv_mode;
assign o_frm        = frm;
assign o_mstatus_tw = tw;
assign o_mcounteren = mcounteren;
assign o_mprv       = mprv;
assign o_mpp        = mpp;
assign o_pmp        = pmp;

endmodule
