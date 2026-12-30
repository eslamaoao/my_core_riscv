# UVM environment

It tests the whole core, and its scoreboard asks the
[HTML core explorer](../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html): the page runs **live, side
by side with the RTL**, and 136 signals are compared in every clock cycle.

```powershell
node dv/run.js
```

| Command | What it does |
|---|---|
| `node dv/run.js` | All tests, about 5 minutes. The report is `build/dv/report.html` |
| `node dv/run.js full` | Many more random programs |
| `node dv/run.js random reset` | Only the tests with these words in their name |
| `node dv/run.js my.s` | Your own program |
| `node dv/run.js list` | The names of all tests |
| `node dv/run.js live random_1` | One test, and you watch the RTL in the browser |
| `node dv/planted_bugs.js` | Tests the tests: puts 89 bugs into copies of the design, one at a time |

`seed=7` gives other random numbers, and the same seed always gives the same tests. `jobs=2` runs only two simulators at a
time, `uvm=high` writes every finished instruction into the log.

You need [Node.js](https://nodejs.org) and one of the two simulators [below](#simulators).

## Watch the RTL in the browser

```powershell
node dv/run.js live page=21
```

The page opens in the browser, but now it shows the **real RTL simulation**. Play, Next and the speed control the simulator:
when you press Pause, ModelSim stops too. You can always go back and look at every cycle that has happened.

The page is also a debugger for the RTL. The console, the breakpoints and the menus work as usual, but the RTL makes the
cycles:

| You want | Menu or console |
|---|---|
| Run until something happens | "Jump to", or `run`, `goto loop`, `find x5 3` |
| Stop at a line, a register, a signal, a condition | Click left of a line, or `bp loop if x11 == 4`, `watch mstatus`, `when ex_busy == 1` |
| Go on by one instruction, or by a whole function | The buttons in the view Trace, or `step -into`, `step -over`, `step -out` |
| An interrupt in the RTL | "Interrupt", or `force irq 16`. In a cycle that you choose: `force irq 16 -at 300` |

Only the program and the machine cannot change: they belong to the test. The Stop button or Esc ends a long run.

On the right you see what the scoreboard says. If RTL and page differ, the simulation stops there, the page goes to this
cycle, the signals are listed with both values, and the place is red. Here somebody has put a wrong bit into the XOR of the ALU:

![The live view stops at a wrong XOR result](live/live-view.png)

`live` works with every test (`live hazard_1`), with your own program (`live my.s`) and with each program of the page
(`live page=0` to `page=25`). You can watch several at the same time. Close the tab to end the simulation.

## How it works

```
             +-------------------------------- rv_rt_top --------------------------------+
             |   core, ITCM, DTCM, interrupt controller, timer                           |
             +---^------------^------------^------------^------------^-------------+-----+
                 |            |            |            |            |             |
   agents:      irq          ahb         flash      bit_error       apb          probe
             interrupts   SRAM, flash,  lines for   bits turn     registers    all signals,
                          devices       the cache   around        over APB     every cycle
                 |            |            |            |                          |
                 +------------+-----+------+------------+                          |
                                    |  what happened outside the core              |
                                    v                                              v
                               reference --------- what the page says -------> scoreboard
                                    ^                                          coverage
                                    |  one message per clock cycle
                                    v
                          html_model.js: the model out of the page, in Node.js
                                    |
                                    v  only with "live"
                              the page in your browser
```

The world around the core belongs to UVM: how long a memory needs, when an interrupt comes, which bits turn around. The
reference model tells the page exactly the same, and the page does the same clock cycle. So the tests can be completely
random, and still every signal has a right answer.

The scoreboard compares, from easy to exact: every finished **instruction**, every **bus** transfer, all **signals** in every
cycle, at the end the registers, the memory, the UART and the LEDs, and the reports of bit errors. A message looks like this:

```
UVM_ERROR [SCOREBOARD] made by UVM, number 1, cycle 197: 1 signal is different
      ex_result            page c210c37b, RTL c210c37f
      ID add x4, x7, x5 | EX xori x7, x6, 352 | MEM - | WB lw x6, 61(x8)
```

So it names the clock cycle, the signals, and the instruction in every stage. To see it happen, start the same test again
with `live`, for example `node dv/run.js live hazard_1`. The seed is the same, so everything happens again in the same cycle.

## The tests

| Test | What it does |
|---|---|
| `page` | The 26 programs of the page, with everything that happens in them |
| `programs` | Directed programs: `dv/tests/programs`, `tb/core/corner_cases`, `fw/examples` |
| `programs_wild` | The same programs with random interrupts, bus errors and bit errors |
| `random` | Random programs with a bit of everything, in a random world |
| `hazard` | Programs made by UVM: nearly every instruction needs the result of one of the last three |
| `reset` | A reset in the middle: during a divide, while the core sleeps, when a store is half done, ... |
| `registers` | Every register of the interrupt controller and the timer, with a UVM register model |
| `faster_core` | The core with more pipeline registers (`MUL_LAT`, `FPU_ADDMUL_LAT`) |

Interrupts do not only come at random times. Half of the time a sequence waits for a special situation, for example a
divide in EX or a store over two words, and raises the interrupt just then (`moment_irq_seq`).

The [verification plan](../docs/05-verification-validation/README.md) says which requirement is tested where.

## Where to find what

| Folder | What is in it |
|---|---|
| `top/` | [`rv_rt_tb_top.sv`](top/rv_rt_tb_top.sv): design, interfaces, start. `ahb_to_apb.sv`: the bridge that a chip has here |
| `env/` | [`rv_rt_env.svh`](env/rv_rt_env.svh): start reading here. Reference model, scoreboard, coverage, sequences, register model |
| `tests/` | The tests, and directed programs in assembler |
| `uvc/` | One agent for each interface: `ahb`, `apb`, `irq`, `flash`, `bit_error`, `probe` |
| `model/` | The link to the page: `html_model_pkg.sv` (class), `html_model_dpi.c` (pipes), `html_model.js` (Node.js) |
| `live/` | The live view in the browser |

## Your own test

A test is a class with two short functions: which programs, and in which world. This one runs the hazard programs of UVM
with a very slow bus:

```systemverilog
class slow_bus_vseq extends random_vseq;
  `uvm_object_utils(slow_bus_vseq)

  function new(string name = "slow_bus_vseq");
    super.new(name);
  endfunction

  virtual task run_bus();
    page_bus_seq seq = page_bus_seq::type_id::create("bus_seq");
    seq.waits = '{16, 16, 16, 20};
    seq.start(p_sequencer.bus, this);
  endtask
endclass

class slow_bus_test extends rv_rt_hazard_test;
  `uvm_component_utils(slow_bus_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function program_vseq create_run(string what);
    slow_bus_vseq run = slow_bus_vseq::type_id::create("run");
    return run;
  endfunction
endclass
```

Put it into `tests/`, include the file in `rv_rt_test_pkg.sv`, and add a line to the list in `run.js`.

A new coverage question is one line in `make_plan()` in [`rv_rt_coverage.svh`](env/rv_rt_coverage.svh), and one `hit()` in
the place where you see the situation.

## Simulators

| | ModelSim Starter 10.1d | Questa Sim 2026.3 | Questa Starter 2024.3 |
|---|---|---|---|
| Price | free | needs a licence server | free, but you need a licence file from [altera.com/sslc](https://www.altera.com/sslc) |
| UVM | 1.1c | 1.2 | 1.2 |
| Random numbers | functions `throw_dice()` | the constraints, with the solver | the constraints, with the solver |
| Tried | all tests | all tests | compiles and elaborates, not run |

`run.js` takes ModelSim, unless `SALT_LICENSE_SERVER` names the licence of Questa, a server or a file. Without the variable it takes ModelSim again:

```powershell
$env:SALT_LICENSE_SERVER = "port@server"
```

If your simulator is in another folder, set `MODELSIM` or `QUESTA` to the folder with `vsim.exe`.

Three things are special because ModelSim Starter can do less:

- It has no constraint solver. So every random class has its constraints **and** a function `throw_dice()` that makes the
  same choice. The macro `` `RANDOMIZE `` takes the right one.
- It can not load covergroups. `cover_pkg.sv` does the same with two small classes, and works in every simulator.
- It slows itself down for big designs, by about ten times the time that it measures. So the page works in parallel, some
  cycles behind the RTL, and in the live view the simulator really stops while you look.
