# RTL of the RV-RT core

SystemVerilog, for FPGA and ASIC synthesis. Compile order: [`rv_rt.f`](rv_rt.f).

## Where to start reading

1. [`top/rv_rt_core.sv`](top/rv_rt_core.sv): the five stages and the controller, with a drawing.
2. [`common/core_pkg.sv`](common/core_pkg.sv): the records that travel between the stages. If you know these, you know the
   interfaces.
3. The top file of a stage, for example [`id/id_stage.sv`](id/id_stage.sv). Each one starts with a drawing of its blocks.

## All modules

| Folder | File | What it does | Spec |
|---|---|---|---|
| `top` | `rv_rt_top` | Core, private memories, interrupt controller, timer and bus bridge. This goes into a chip | README 6, 9 |
| | `rv_rt_core` | The five stages and the controller | README 6 |
| `if` | `if_stage` | IF top, and the IF/ID register | IF |
| | `if_next_addr` | Which word to fetch now; jumps through the interrupt table | IF 5 |
| | `if_addr_decoder` | Boot ROM, ITCM, flash or nothing | IF 6 |
| | `if_request_ctrl` | Sends requests, sorts the answers | IF 8 |
| | `if_icache` | 4 KB cache for code in flash, 2 ways, parity | IF 10 |
| | `if_prefetch_fifo` | Three words in stock | IF 11 |
| | `if_aligner` | Cuts 16-bit and 32-bit instructions out of the words; the PC | IF 12 |
| | `if_rvc_expander` | 16-bit instruction to 32-bit instruction | IF 13 |
| `id` | `id_stage` | ID top, and the ID/EX register | ID |
| | `id_decoder`, `id_fp_decoder` | One table row per instruction | ID 4, 10 |
| | `id_exception` | The seven checks for illegal instructions | ID 9 |
| | `id_imm_gen` | Immediate | ID 5 |
| | `id_regfile` | 31 registers, 3 read ports, 1 write port | ID 7 |
| | `id_fwd_mux` | Newest value of a register, from EX, MEM or WB | ID 7.4 |
| | `id_hazard_unit` | Load-use stall | ID 8 |
| `ex` | `ex_stage` | EX top, and the EX/MEM register | EX |
| | `ex_alu` | Add, shift, compare, logic | EX 4.1 |
| | `ex_branch_unit` | Taken or not, and the target | EX 5 |
| | `ex_multiplier` | All four multiplies in the same time | EX 4.2 |
| | `ex_divider` | Always 33 cycles | EX 4.3 |
| `ex/fpu` | `ex_fpu` | FPU top: the 22 Zfinx instructions | EX 4.4 |
| | `fpu_mul_add` | Add, multiply and the four fused operations | EX 4.4 |
| | `fpu_div_sqrt` | Divide and square root, 2 bits per cycle | EX 4.4 |
| | `fpu_simple` | Sign, min, max, compare, classify | EX 4.4 |
| | `fpu_to_int`, `fpu_from_int` | Conversions | EX 4.4 |
| | `fpu_unpack`, `fpu_normalizer`, `fpu_round`, `fpu_pipe` | Shared parts | |
| `mem` | `mem_stage` | MEM top, and the MEM/WB register | MEM |
| | `lsu` | Load/store unit: requests in EX, answers in MEM | MEM 1.1, 4 |
| | `lsu_split` | One or two words, and all access rules | MEM 4.2, 7 |
| | `lsu_request_fsm` | Sends the one or two requests | MEM 5.1 |
| | `lsu_amo_alu` | What an atomic writes back | MEM 4.6 |
| | `lsu_load_align` | Picks the loaded bytes | MEM 4.4 |
| `wb` | `wb_stage` | WB top | WB |
| | `csr_file` | Control and status registers | WB 2.1 |
| | `trap_unit` | Which trap, and where to go on | WB 2.2, 2.3 |
| `ctrl` | `pipeline_ctrl` | Who waits, what is thrown away, where IF goes on | CTRL |
| `irq` | `clic` | 64 interrupts with levels | WB 2.3 |
| | `mtimer` | Machine timer | REQ-IRQ-006 |
| `memories` | `itcm`, `dtcm` | Fast memories for code and data | IF 9, MEM 2.5 |
| | `tcm_ram` | Memory with error correction | MEM 2.2 |
| | `boot_rom` | First code after reset | IF 9 |
| `bus` | `data_demux` | Sends each access to the right memory | MEM 2.5 |
| | `obi_to_ahb` | Bridge to the AHB-Lite bus, with a time limit | MEM 2.4, 4.3 |
| `common` | `core_pkg`, `memory_map_pkg`, `ecc_pkg` | Types, addresses, error correction | |
| | `pmp_checker` | Memory protection | IF 7 |
| | `ram_1rw` | Plain memory. Replace its inside with a macro for a chip | |

The packages `if_pkg`, `id_pkg`, `fpu_pkg` and `wb_pkg` have the types and constants that only their own stage uses.

## Settings of `rv_rt_top`

| Parameter | Default | Meaning |
|---|---|---|
| `MUL_LAT` | 1 | Cycles of a multiply: 1 or 2 |
| `FPU_ADDMUL_LAT` | 1 | Pipeline registers in FP add and multiply: 1 to 5. The instruction needs one cycle more |
| `FPU_OTHERS_LAT` | 1 | The same for FP compare and convert: 1 or more |
| `FPU_DIVSQRT_CYCLES` | 19 | Cycles of FP divide and square root: 17 or more |
| `BUS_TIMEOUT` | 16 | Waiting cycles before the bridge gives up on a device |
| `ROM_FILE` | `fw/boot/boot_rom.hex` | Program in the boot ROM |

The defaults are the numbers of the specs and of the core explorer. For a fast clock on an FPGA use `MUL_LAT` 2 and
`FPU_ADDMUL_LAT` 5.

## Rules of the code

- `begin` stands on its own line, indented by one space, and `end` under it.
- Ports are lower case: `i_` for inputs, `o_` for outputs.
- A state machine has three `always` blocks: state transition, next state, outputs.
- A bubble only clears the bits that can do something. Data bits do not matter then.
- One clock, one reset: active low, asserted at any time, released with the clock. Only the first PC and the first `mtvec`
  are loaded with the clock during reset, because their values come from outside the core.
