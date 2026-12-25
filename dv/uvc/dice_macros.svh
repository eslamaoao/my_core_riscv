// -----------------------------------------------------------------------------
// File   : dice_macros.svh
// Owner  : Eslam Ashraf
// Brief  : `RANDOMIZE(item) chooses new random values, with or without a constraint solver
// -----------------------------------------------------------------------------
// Compile with +define+HAS_SOLVER if the simulator has a solver. The free ModelSim has none,
// see dice_pkg.sv.
// -----------------------------------------------------------------------------

`ifndef DICE_MACROS_SVH
`define DICE_MACROS_SVH

`ifdef HAS_SOLVER
 `define RANDOMIZE(ITEM) if (!ITEM.randomize()) `uvm_fatal("RANDOM", "the constraints cannot be solved")
`else
 `define RANDOMIZE(ITEM) ITEM.throw_dice();
`endif

`endif
