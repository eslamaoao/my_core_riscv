// -----------------------------------------------------------------------------
// File   : wb_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Records between the trap unit, the CSR file and the interrupt controller
// Spec   : WB stage specification, sections 1.4 and 2
// -----------------------------------------------------------------------------

package wb_pkg;

// The most urgent interrupt that waits in the CLIC
typedef struct packed
{
  logic        valid;
  logic [5:0]  id;                   // number of the source, 0 to 63
  logic [7:0]  level;                // how urgent, 255 is the highest
  logic        shv;                  // 1 = jump straight to its own handler
} irq_t;

// What a trap or an MRET changes in the CSRs. The trap unit decides, the CSR file
// stores.
typedef struct packed
{
  logic        enter;                // a trap is taken
  logic        is_irq;               // it is an interrupt
  logic [11:0] cause;
  logic [31:0] epc;                  // where to continue later
  logic [31:0] tval;                 // exceptions only
  logic [7:0]  level;                // interrupts only: the new active level
  logic        leave;                // MRET: back to the state before the trap
} trap_update_t;

// CSR values that the trap unit needs
typedef struct packed
{
  logic        mie;                  // interrupts are allowed in machine mode
  logic [31:0] mtvec;                // address of the common trap handler
  logic [31:0] mtvt;                 // address of the table with interrupt handlers
  logic [31:0] mepc;
  logic [7:0]  mintthresh;           // only higher levels may interrupt
  logic [7:0]  active_level;         // level of the interrupt that runs now
} trap_csrs_t;

endpackage
