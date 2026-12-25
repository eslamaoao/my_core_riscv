# Verification plan

What we test, how we know that the answer is right, and when we have tested enough (REQ-TST-011).

## Who says what is right?

The [HTML core explorer](../04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html) is the golden model. The
UVM environment in [`dv/`](../../dv/README.md) runs the page and the RTL side by side and compares them:

| Level | What is compared | When |
|---|---|---|
| Instructions | address, register, value, trap | every finished instruction |
| Bus | address, bytes and data of every AHB-Lite transfer | every transfer |
| Signals | 136 signals of all five stages, the controller, the CSRs and the interrupt controller | every clock cycle |
| Result | all registers, all used memory, UART, LEDs | end of every program |

So most requirements need no test of their own that knows the right answer. A test only has to bring the core into the
situation, and the coverage shows that it did.

Four things do not depend on the page:

- `rv_rt_sva.sv` has rules that must hold in every cycle, and the AHB agent checks the rules of the bus.
- The register model (`dv/env/rv_rt_regs.svh`) knows the registers of the interrupt controller and the timer.
- UVM knows which words it has damaged. So it checks every report of a bit error: the right word, 1 or 2 wrong bits.
- Floating point is compared with exact arithmetic (`tb/ex/fpu_ref.js`), because the page is sometimes wrong in the last bit.

## Requirements and tests

"Coverage" is the name of the question in the report (`build/dv/report.html`). A requirement is covered when all bins of
its questions were seen.

| Requirement | How the tests get there | Coverage |
|---|---|---|
| REQ-ISA-001, 002, 003, 005, 006 | `random`, `hazard`, all programs of the page, `muldiv.s`, `rounding.s`, `csrs.s` | Instructions, Position in the word, Atomics |
| REQ-ISA-004 | `compressed.s`, `random` | 16-bit instructions |
| REQ-ISA-005 | `rounding.s`: every operation in every rounding mode | Rounding, Float flags |
| REQ-ISA-007 | `csrs.s`: counters run over from 32 to 64 bits | CSRs |
| REQ-ISA-008 | `random` has illegal instructions, `csrs.s` writes read-only CSRs | Exceptions |
| REQ-ISA-009 | 40 % of the random programs run in user mode, `user_csrs.s` | Changes of the mode, Exceptions |
| REQ-ISA-010, 011, REQ-SEC-005 | `protection.s`, `pmp_lock.s`, `mprv.s`, `random` | Memory protection, Protection regions, Refused accesses |
| REQ-CORE-003 | `random`, `hazard` | Branches |
| REQ-CORE-004 | `hazard`: three of four operands come from one of the last three instructions, `hazards.s` | Forwarding, Reasons to wait |
| REQ-CORE-005, 007 | every test: the page has the documented number of cycles, and each cycle is compared | Reasons to wait |
| REQ-MEM-001, 002 | `random`, `hazard`, `refused.s` | Position in the word, Refused accesses |
| REQ-MEM-003, 004 | `random` with 0 to 16 waiting cycles, errors, and devices that never answer | Memories, Bus |
| REQ-MEM-005, REQ-SAF-001, 002, 003 | bits of the ITCM and DTCM turn around while the program runs, `ecc_store.s`, `itcm_data.s` | Wrong bits in the memories |
| REQ-MEM-012 | programs in the flash, random time for every word, `cache.s`, `fence_i.s` | Instruction cache, Cache controller |
| REQ-BUS-002 | rules of the bus in the AHB agent, `registers` over APB | Bus |
| REQ-BOOT-001, 002 | every program starts with a reset, and 36 programs are cut off by one | Reset in the middle |
| REQ-IRQ-001 | interrupts at random times and in chosen situations, `levels.s`, `two_interrupts.s`, `user_irq.s` | Interrupts, Interrupted |
| REQ-IRQ-005 | interrupts and traps between LR and SC | Atomics |
| REQ-IRQ-006 | programs that use the timer, `registers` | Interrupts |
| REQ-IRQ-010, 011, 012 | `random`: traps right behind loads, stores, CSR writes and other traps | Exceptions, Thrown away by a trap |
| REQ-PPA-007 | WFI in random programs, program 24 of the page | Pipeline controller, Interrupts |

## When is it enough?

1. All tests pass.
2. Every bin of the coverage was seen. A bin that can not happen is taken out, and the report shows the reason.
3. Bugs that we plant ourselves are found (`dv/planted_bugs.js`). This tests the tests: of 89 bugs, UVM finds 78, 8 are
   harmless, and 3 are in places that only the tests of the single blocks can reach.

## What the UVM environment does not test

| What | Why | Where it is tested |
|---|---|---|
| Errors of the flash, parity errors in the instruction cache | the page does not know them | `tb/if/tb_if_icache.sv` |
| Every 16-bit code, every instruction word, every 2-bit error | too many for a whole core | `tb_if_rvc`, `tb_id_decoder`, `tb_ecc` |
| Hard cases of floating point | they need numbers made for them | `tb_ex_fpu` |
| The real boot ROM file and the start from flash | not part of the page | `tb_boot` |
| The official RISC-V compliance tests (REQ-TST-010) | they need the RISC-V compiler | open |
| Clock speed, area, power | not a question for a simulation | [`reports/`](../../reports/README.md) |

## Known limits of the page

The page is the golden model, but it is a model. In these cases the tests stay away from it, or use something else:

1. **Floating point:** JavaScript rounds twice, so a few results have a wrong last bit or flag. The environment uses exact
   arithmetic there.
2. **Counters above 2^53:** `mcycle` and `minstret` are JavaScript numbers in the page. Above 2^53 they lose their lowest
   digits. The RTL is right (found with `csrs.s`).
3. **A store that needs two bus transfers:** the page sees one access. If only the second transfer fails, both trap, but the
   RTL has already written the first bytes.
4. **Reports of bit errors:** the page reports them one cycle earlier than the RTL. So UVM checks the reports itself.
5. **A region of 4 bytes above 4 GB** in the memory protection: the page compares 32 address bits, the RTL 34.
