# Tests

One command compiles the design and runs everything, about 2 minutes:

```powershell
node tb/run.js
```

| Command | What it runs |
|---|---|
| `node tb/run.js` | All tests |
| `node tb/run.js full` | The same with many more random programs, and all instruction words |
| `node tb/run.js my.s` | Only your own program, on the RTL and on the HTML page |
| `node tb/run.js fpu clic` | Only the tests with these words in their name |
| `node tb/planted_bugs.js` | Tests the tests: puts 89 bugs into copies of the design, one at a time. About 25 minutes |
| `node tb/core/latency.js` | No test: measures how long an interrupt takes |

There is also a [UVM environment](../dv/README.md) in `dv/`. It tests the whole core with random interrupts, bus errors and
bit errors, and measures the coverage. The tests here are faster, and they also test the single blocks.

You need [Node.js](https://nodejs.org) and ModelSim or Questa. The free ModelSim Starter Edition is enough. Questa is
used if `SALT_LICENSE_SERVER` names its licence. If the script does not find the simulator, set its folder first (`QUESTA` or
`MODELSIM`):

```powershell
$env:MODELSIM = "C:\path\to\win32aloem"
```

## The golden model is the HTML core explorer

[`rv-rt-core-explorer.html`](../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html) simulates the whole
core. `golden_core.js` runs the same page without a browser and writes down what every signal must be.
`tb_core_golden.sv` runs the same program on the RTL and compares **136 signals in every clock cycle**.

The random programs jump into nothing, use atomics on the wrong memory, cross the end of words and get interrupts at any
time. Bits in the memories flip while they run. `random_programs.js` lists all the pieces they are made of.

`core/corner_cases` has short programs for cases that random programs almost never hit: two interrupts close together,
`MPRV`, locked memory regions, interrupts in user mode, and bit errors in ITCM data.

If something differs, the message tells where to look. Open the program in the page and go to that cycle:

```
MISMATCH  "A load across two words", cycle 12
          ID add x3, x1, x2 | EX lw x5, 2(x4) | MEM -
          data_req.be        golden 000000000000000c   RTL 0000000000000003
```

To check your own program, write it in the page ("Your turn"), save the text as `my.s` and run `node tb/run.js my.s`. A
comment like `# irq 16 at 120` raises interrupt line 16 in cycle 120, and `# flip 2 bits of 0x20000004 at 50` damages a
word in the ITCM or DTCM. There are examples in [`fw/examples`](../fw/examples).

**One exception:** the page calculates floating-point numbers with JavaScript. A few results have a wrong last bit or a
wrong flag. There the exact arithmetic of `ex/fpu_ref.js` counts, and the script says how often that happened.

## All testbenches

| Folder | Testbench | What it checks |
|---|---|---|
| `core` | `tb_core_golden` | The whole core against the page: its 26 programs, random programs, your own |
| | `rv_rt_sva` | Rules that must hold in every cycle (assertions) |
| | `tb_boot` | From reset to a program from the flash, with the real boot ROM |
| `id` | `tb_id_golden`, `tb_id_stage`, `tb_id_decoder` | The decode stage alone, see [`id/run.do`](id/run.do) |
| `if` | `tb_if_rvc` | All 16-bit instructions |
| | `tb_if_icache` | Cache with bit errors and flash errors, which the page does not have |
| `ex` | `tb_ex_fpu` | Floating point against exact arithmetic, all rounding modes and flags |
| | `tb_ex_muldiv` | Multiply and divide |
| `common` | `tb_ecc` | Every 1-bit and every 2-bit error |
| | `tb_pmp` | Memory protection against the page |
| `bus` | `tb_obi_to_ahb` | Bus bridge with waits, errors and dead devices |
| `irq` | `tb_clic` | Interrupt controller |
