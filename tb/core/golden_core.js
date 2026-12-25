// -----------------------------------------------------------------------------
// File   : golden_core.js
// Owner  : Eslam Ashraf
// Brief  : Runs programs in the core explorer and writes down what the whole core
//          must do in every clock cycle
// -----------------------------------------------------------------------------
// The HTML core explorer is the golden model:
//
//   docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html
//
// core_model.js takes the model out of the page, and this script runs programs in it.
//
//   node tb/core/golden_core.js build/core/golden.txt                the page's programs
//   node tb/core/golden_core.js build/core/random.txt random 3 30    30 random programs,
//                                                                    seed 3
//   node tb/core/golden_core.js build/core/mine.txt my.s             your own program
//                                                                    (several files are
//                                                                    put together)
//   node tb/core/golden_core.js build/core/c.txt tb/core/corner_cases    every program of
//                                                                    a folder
//
// Settings of the page can be added at the end, for example mulLat=2 fpuLat=2
// fdivCycles=17 for a core with more pipeline registers.
//
// The output file is read by tb_core_golden.sv. Its lines are:
//
//   TEST, SET, BOOT, MEM, GO, REG, CSR, CLIC    prepare a program
//   IRQ, ECC, SWITCH                            something happens in the next cycle
//   S                                           the CSRs have new values
//   C                                           one clock cycle: all signals
//   LASTREG, LASTMEM                            what must be left at the end
//
// An "x" means that the model does not care.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const {CORE, SIGNALS, CSRS, fp, hex, text, readProgram, readSource} = require('./core_model.js');

// =============================================================================
// 1. Run a program and write the file
// =============================================================================

const lines  = [];
let   cycles = 0;
let   used   = new Map();              // memory that the program before has used

function runProgram(title, sim, maxCycles) {
  const s   = sim.s;
  const cfg = sim.cfg;

  lines.push('TEST ' + title);
  lines.push(`SET ${cfg.sramWait} ${cfg.periphWait} ${cfg.flashDataWait} ${cfg.flashWord}`);
  lines.push(`BOOT ${hex(sim.prog.entry)} ${hex(s.csr.mtvec)}`);

  // Memory starts with zeros, except for the program
  for (const address of used.keys()) if (!sim.prog.words.has(address)) lines.push(`MEM ${hex(address)} 0`);
  for (const [address, word] of sim.prog.words) lines.push(`MEM ${hex(address)} ${hex(word)}`);

  lines.push('GO');
  s.rf.forEach((value, r) => { if (r > 0) lines.push(`REG ${hex(r)} ${hex(value)}`); });
  for (const id in s.clic.src) {
    const source = s.clic.src[id];
    lines.push(`CLIC ${hex(+id)} ${hex((source.level << 24) | (source.edge << 17) | (source.shv << 16) | (source.ie << 8))}`);
  }

  let last  = '';
  let first = true;

  for (let n = 0; n < maxCycles && !s.ended; n++) {
    for (const event of sim.events) {
      if (event.c !== s.cycle) continue;
      if (event.t === 'irq') lines.push(`IRQ ${hex(event.id)}`);
      if (event.t === 'ecc') lines.push(`ECC ${hex(event.a & ~3)} ${event.n}`);
      if (event.t === 'sw')  lines.push(`SWITCH ${hex(event.v)}`);
    }

    const now   = sim.step();
    sim.trace.length = 0;                                         // only the page needs it
    const state = CSRS.map(([, value]) => hex(value(now))).join(' ');
    if (state !== last) lines.push(`${first ? 'CSR' : 'S'} ${state}`);
    last  = state;
    first = false;

    const signals = SIGNALS.map(([, value]) => hex(value(now))).join(' ');
    lines.push(`C ${now.c + 1} ${signals} # ID ${text(now.IFID)} | EX ${text(now.IDEX)} | MEM ${text(now.EXMEM)}`);
    cycles++;
  }

  // What is left at the end
  s.rf.forEach((value, r) => { if (r > 0) lines.push(`LASTREG ${hex(r)} ${hex(value)}`); });

  used = new Map(sim.prog.words);
  for (const {a} of sim.memlog) used.set(a, 0);
  for (const address of used.keys()) {
    if (!s.ecc[address]) lines.push(`LASTMEM ${hex(address)} ${hex(s.mem.get(address) || 0)}`);
  }
}

// =============================================================================
// 2. Run everything
// =============================================================================

const settings = {};
const args     = process.argv.slice(2).filter(word => {
  const setting = word.match(/^(\w+)=(\d+)$/);
  if (setting) settings[setting[1]] = +setting[2];
  return !setting;
});
const [file, what, seed = '1', count = '30'] = args;
if (!file) throw new Error('usage: node golden_core.js <output file> [program.s | random <seed> <programs>]');

let done;
lines.push('NAMES ' + [...CSRS, ...SIGNALS].map(([name]) => name).join(' '));

if (!what) {
  for (const scenario of CORE.SCEN) {
    const cfg = {...scenario.cfg, ...settings};
    runProgram(`"${scenario.t}"`, CORE.loadScenario({...scenario, cfg}), 3000);
  }
  done = `${CORE.SCEN.length} programs of the page`;
} else if (what === 'random') {
  const random = require('./random_programs.js');
  const folder = path.dirname(file);
  done = random.run(CORE, +seed, +count, (name, source, cfg, events) => {
    fs.writeFileSync(path.join(folder, name), source);            // ready for the page
    runProgram(name, readSource(name, source, {...cfg, ...settings}, events), 4000);
  });
} else if (fs.statSync(what).isDirectory()) {
  const files = fs.readdirSync(what).filter(name => name.endsWith('.s')).sort();
  for (const name of files) runProgram(name, readSource(name, readProgram(path.join(what, name)), settings), 20000);
  done = files.join(', ');
} else {
  const files  = args.filter(name => name.endsWith('.s'));
  const source = files.map(readProgram).join('\n');
  done = files.map(name => path.basename(name)).join(' + ');
  runProgram(done, readSource(done, source, settings), 100000);
}

lines.push('END');
fs.mkdirSync(path.dirname(file), {recursive: true});
fs.writeFileSync(file, lines.join('\n') + '\n');
console.log(`golden_core.js: ${done}, ${cycles} clock cycles, ${SIGNALS.length + CSRS.length} signals in each`);
if (fp.different) console.log(`golden_core.js: ${fp.different} of ${fp.results} floating-point results of the page were not exact`);
