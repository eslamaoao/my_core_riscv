// -----------------------------------------------------------------------------
// File   : latency.js
// Owner  : Eslam Ashraf
// Brief  : Measures how fast the core reacts to an interrupt (REQ-IRQ-002 to 004)
// -----------------------------------------------------------------------------
//   node tb/core/latency.js
//
// A program runs a loop, and an interrupt line goes up. This is repeated for 200 clock
// cycles in a row, so the line goes up at every point of the loop.
//
//   entry     from the line going up to the first instruction of the handler in EX
//   return    from MRET in EX to the next instruction of the program in EX
//
// The golden model runs the programs. The RTL does the same in every clock cycle, see
// tb_core_golden.sv, so the numbers are true for the RTL as well. They are measurements
// of these programs, not a proof that nothing can take longer.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const vm   = require('vm');

const PAGE  = path.join(__dirname, '../../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html');
const html  = fs.readFileSync(PAGE, 'utf8');
const start = html.indexOf('<script>') + '<script>'.length;
const stop  = html.indexOf('/* ===================== what the page knows', start);
const model = vm.createContext({});
vm.runInContext(html.slice(start, stop) + '\nglobalThis.page = {Sim, assembleProgram};', model);

// -----------------------------------------------------------------------------
// The program: a loop, and a handler for interrupt 16
// -----------------------------------------------------------------------------

const program = (loop, loopPlace, handlerPlace) => `
  .clic 16, 10, 1
  la   x1, table
  csrw mtvt, x1
  la   x20, DTCM
  la   x21, SRAM
  li   x6, 1000
  li   x7, 7
  csrsi mstatus, 8
  la   x1, loop
begin:
  jr   x1
  .align 6
table: .space 64
  .word handler
  ${handlerPlace}
handler:
  addi x5, x5, 1
return:
  mret
  ${loopPlace}
loop:
  ${loop}
  j    loop
end:
  nop`;

const ITCM  = '.org ITCM+0x1000';
const FLASH = '.org FLASH+0x1000';

const CASES = [
  // name, loop, settings of the page, place of the loop, place of the handler
  ['calculations',                               'addi x3, x3, 1\naddi x4, x4, 1',                       {}],
  ['a divide',                                   'div x8, x6, x7\naddi x9, x8, 1',                       {}],
  ['a floating-point divide',                    'fdiv.s x8, x6, x7\naddi x9, x8, 1',                    {}],
  ['loads and stores in the DTCM',               'lw x8, 0(x20)\nadd x9, x9, x8\nsw x9, 4(x20)',         {}],
  ['loads and stores in the SRAM',               'lw x8, 0(x21)\nadd x9, x9, x8\nsw x9, 4(x21)',         {}],
  ['the same, but the bus waits 8 cycles',       'lw x8, 0(x21)\nadd x9, x9, x8\nsw x9, 4(x21)',         {sramWait: 8}],
  ['a load across two words, 16 cycles for each', 'lw x8, 2(x21)\nadd x9, x9, x8',                       {sramWait: 16}],
  ['the program is in the flash',                'addi x3, x3, 1\naddi x4, x4, 1',                       {}, FLASH],
  ['the handler is in the flash',                'addi x3, x3, 1\naddi x4, x4, 1',                       {}, ITCM, FLASH],
];

// -----------------------------------------------------------------------------
// Measure
// -----------------------------------------------------------------------------

// Runs the program with the line going up in this cycle
function measure(code, settings, cycle) {
  const sim = new model.page.Sim(code, settings, [{t: 'irq', id: 16, c: cycle}]);
  const {handler, loop, end} = code.sym;
  let   entry = null;
  let   mret  = null;

  for (let n = 0; n < 2000; n++) {
    const now = sim.step();
    const pc  = now.IDEX.valid ? now.IDEX.pc : null;

    if (entry === null && pc === handler)           entry = now.c - cycle;
    if (entry !== null && pc === code.sym.return)   mret  = now.c;
    if (mret  !== null && pc >= loop && pc < end)   return {entry, back: now.c - mret};
  }
  throw new Error('the interrupt was not taken');
}

// The cycle in which the program jumps to the loop
function beginOf(code, settings) {
  const sim = new model.page.Sim(code, settings, []);
  for (let n = 0; n < 200; n++) {
    const now = sim.step();
    if (now.IDEX.valid && now.IDEX.pc === code.sym.begin) return now.c;
  }
  throw new Error('the program does not reach its loop');
}

const range = values => {
  const [low, high] = [Math.min(...values), Math.max(...values)];
  return (low === high ? `${low}` : `${low} to ${high}`).padEnd(11);
};

console.log('While the core runs                            entry      return     (clock cycles)');
for (const [name, loop, settings, loopPlace = ITCM, handlerPlace = ''] of CASES) {
  const code = model.page.assembleProgram(program(loop, loopPlace, handlerPlace));
  if (code.errors.length > 0) throw new Error(`${name}: ${code.errors[0].msg}`);

  const first = beginOf(code, settings);
  const runs  = Array.from({length: 200}, (_, n) => measure(code, settings, first + n));
  console.log(name.padEnd(46), range(runs.map(run => run.entry)) + range(runs.map(run => run.back)));
}
