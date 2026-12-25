// -----------------------------------------------------------------------------
// File   : rv_rt_env_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : The UVM environment of the core. Start reading with rv_rt_env.svh.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"
`include "dv/uvc/dice_macros.svh"

package rv_rt_env_pkg;

import uvm_pkg::*;
import memory_map_pkg::*;
import dice_pkg::*;
import probe_pkg::*;
import irq_pkg::*;
import ahb_pkg::*;
import flash_pkg::*;
import bit_error_pkg::*;
import apb_pkg::*;
import html_model_pkg::*;
import core_pkg::*;
import cover_pkg::*;
import riscv_opcodes_pkg::*;

`include "dv/env/rv_rt_chip.svh"
`include "dv/env/rv_rt_env_cfg.svh"
`include "dv/env/rv_rt_view.svh"
`include "dv/env/rv_rt_reference.svh"
`include "dv/env/rv_rt_scoreboard.svh"
`include "dv/env/rv_rt_coverage.svh"
`include "dv/env/rv_rt_env.svh"
`include "dv/env/rv_rt_program.svh"
`include "dv/env/rv_rt_regs.svh"
`include "dv/env/rv_rt_seqs.svh"
`include "dv/env/rv_rt_vseqs.svh"

endpackage
