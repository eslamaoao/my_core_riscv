// -----------------------------------------------------------------------------
// File   : if_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Names and records used only inside the IF stage
// Spec   : IF stage specification, sections 11 and 16
// -----------------------------------------------------------------------------

package if_pkg;

// Why a fetch failed (IF spec 16). For debug only: software always sees the same
// exception, an instruction access fault.
typedef enum logic [1:0]
{
  FLT_PMP       = 2'b00,             // memory protection does not allow it
  FLT_NO_MEMORY = 2'b01,             // no instruction memory at this address
  FLT_ITCM      = 2'b10,             // two wrong bits in the ITCM
  FLT_FLASH     = 2'b11              // the flash reported an error
} fault_cause_e;

// One word in the prefetch FIFO. A failed fetch also takes a place, so it reaches ID
// in the right order.
typedef struct packed
{
  logic [31:0]  data;
  logic         fault;               // the fetch failed, data means nothing
  fault_cause_e cause;
  logic         vec;                 // it was a read of the interrupt handler table
} fetch_word_t;

endpackage
