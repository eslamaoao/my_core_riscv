// -----------------------------------------------------------------------------
// File   : html_model.js
// Owner  : Eslam Ashraf
// Brief  : The HTML core explorer as the reference model of the UVM environment
// -----------------------------------------------------------------------------
// The simulator starts this program, see html_model_dpi.c. It runs the model out of the page
// and answers questions. In every clock cycle the UVM environment tells what happened outside
// the core, and gets back what all signals of the core must be.
//
// Lines of text that it understands:
//
//   page <n>              load program n of the page, 0 is the first
//   file <name.s>         load a program from a file
//   random <seed>         load a random program
//   source <lines>        load the program in the next lines
//   pieces <seed> <lines> the same, with the usual frame of random_programs.js around it
//   where <cycle>         which instruction was in which stage in this cycle?
//   final                 what must be in the registers and in the memory now?
//   say <text>            a message for the live view, see dv/live
//
// A clock cycle is the letter S and 8 numbers of 32 bits:
//
//   0, 1   interrupt lines that go up (64 bits)     4   cycles until the next flash word, or 0
//   2      waiting cycles of a new transfer, or -1  5   address of a bit error
//   3      1 = this transfer ends with an error     6   number of wrong bits, 0 = none
//                                                   7   value of the switches
//
// The answer has a value of 64 bits for every signal, then a mask for every signal (a 0 bit
// means "the model does not care"), and 4 numbers: 1 = the program has ended, 2 = the browser
// already wants the next cycle too; instructions finished; and 64 bits with interrupt lines that
// somebody raises in the live view.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const {CORE, SIGNALS, CSRS, text, readProgram, readSource} = require('../../tb/core/core_model.js');
const random    = require('../../tb/core/random_programs.js');
const {Stepper} = require('./stepper.js');

// Options: settings of the page, for example mulLat=2, and live=<port> for the live view
const settings = {};
const options  = {};
for (const word of process.argv.slice(2)) {
  const [name, value] = word.split('=');
  if (/Lat$|Cycles$/.test(name)) settings[name] = +value;
  else                           options[name]  = value;
}
const live = options.live ? require('../live/server.js').start(+options.live) : null;

const COMPARED = [...CSRS, ...SIGNALS].map(([, value]) => value);

let sim      = null;
let stepper  = null;
let recent   = [];                     // what the model did in the last 100 cycles
let switches = 0;

// =============================================================================
// 1. Load a program
// =============================================================================

// The answer tells the simulator everything about the program. A line starts with what it is.
function load(title, source, cfg = {}, events = []) {
  sim      = readSource(title, source, {...cfg, ...settings}, events);
  stepper  = new Stepper(sim);
  recent   = [];
  switches = 0;

  const {s, prog} = sim;
  const lines     = [];
  const state     = {priv: s.priv, csr: {...s.csr, mcause: sim.mcause()}};
  const hex       = value => (Number(value) >>> 0).toString(16);

  lines.push(`title ${title}`);
  lines.push(`boot ${hex(prog.entry)} ${hex(s.csr.mtvec)}`);
  lines.push(`waits ${sim.cfg.sramWait} ${sim.cfg.periphWait} ${sim.cfg.flashDataWait} ${sim.cfg.flashWord}`);
  for (const [address, word] of prog.words) lines.push(`mem ${hex(address)} ${hex(word)}`);
  s.rf.forEach((value, r) => { if (r > 0) lines.push(`reg ${r} ${hex(value)}`); });
  CSRS.forEach(([, value], k) => lines.push(`csr ${k} ${hex(value(state))}`));
  for (const id in s.clic.src) {
    const {level, edge, shv, ie} = s.clic.src[id];
    lines.push(`clic ${id} ${hex((level << 24) | (edge << 17) | (shv << 16) | (ie << 8))}`);
  }

  // Interrupts and bit errors that belong to the program. UVM makes them happen, so the model
  // forgets them here and gets them back in their cycle.
  for (const event of sim.events) {
    if (event.t === 'irq') lines.push(`irq ${event.c} ${event.id}`);
    if (event.t === 'ecc') lines.push(`flip ${event.c} ${hex(event.a)} ${event.n}`);
    if (event.t === 'sw')  lines.push(`switches ${event.c} ${hex(event.v)}`);
  }
  sim.events = [];
  if (live) live.load(title, source, sim.cfg);
  return lines;
}

const LOAD = {
  page:   n    => { const {t, src, cfg, ev} = CORE.SCEN[+n]; return load(`"${t}"`, src, cfg, ev); },
  file:   name => load(path.basename(name), readProgram(name)),
  random: seed => load(`random_${seed}.s`, random.source(+seed)),
};

// =============================================================================
// 2. One clock cycle
// =============================================================================

const REQUEST = 1 + 8 * 4;                                          // bytes
const answer  = Buffer.alloc(COMPARED.length * 16 + 16);
const ONES    = 0xFFFFFFFF;

// Writes the value of signal k and its mask
function put(k, value) {
  const at = 8 * k, care = 8 * (COMPARED.length + k);
  let low = 0, high = 0, careLow = ONES, careHigh = ONES;

  if (value === null || value === undefined) {
    careLow = careHigh = 0;
  } else if (typeof value === 'string') {                           // hexadecimal, x = do not care
    const digits = value.padStart(16, '0');
    const part   = (from, digit) => parseInt(digits.slice(from, from + 8).replace(/[0-9a-fx]/g, digit), 16);
    high     = part(0, d => d === 'x' ? '0' : d);
    low      = part(8, d => d === 'x' ? '0' : d);
    careHigh = part(0, d => d === 'x' ? '0' : 'f');
    careLow  = part(8, d => d === 'x' ? '0' : 'f');
  } else {
    low = Number(value) >>> 0;
  }
  answer.writeUInt32LE(low, at);
  answer.writeUInt32LE(high, at + 4);
  answer.writeUInt32LE(careLow, care);
  answer.writeUInt32LE(careHigh, care + 4);
}

function step(request) {
  const word = n => request.readUInt32LE(1 + 4 * n);
  const irq  = [];
  for (let id = 0; id < 64; id++) if ((word(id >> 5) >>> (id & 31)) & 1) irq.push(id);

  const input = {
    irq,
    waits: word(2) | 0,
    error: word(3) !== 0,
    flash: word(4),
    flip:  word(6) ? {address: word(5), bits: word(6)} : null,
    sw:    word(7) !== switches ? word(7) : null,
  };
  switches = word(7);

  const now = stepper.step(input);
  sim.trace.length = 0;                                             // only the page needs it
  recent.push(now);
  if (recent.length > 100) recent.shift();
  if (live) live.cycle(input);

  COMPARED.forEach((value, k) => put(k, value(now)));
  answer.writeUInt32LE((now.ended ? 1 : 0) | (live && live.goesOn() ? 2 : 0), COMPARED.length * 16);
  answer.writeUInt32LE(now.retired, COMPARED.length * 16 + 4);
  const [low, high] = live ? live.raised() : [0, 0];
  answer.writeUInt32LE(low,  COMPARED.length * 16 + 8);
  answer.writeUInt32LE(high, COMPARED.length * 16 + 12);
  return answer;
}

// =============================================================================
// 3. Other questions
// =============================================================================

// The simulator can be some cycles behind, so it says which one it means.
function where(cycle) {
  const now = recent.find(({c}) => c === cycle);
  if (!now) return ['nothing is known about this cycle'];
  return [`ID ${text(now.IFID)} | EX ${text(now.IDEX)} | MEM ${text(now.EXMEM)} | WB ${text(now.MEMWB)}`];
}

function final() {
  const {s}   = sim;
  const hex   = value => (Number(value) >>> 0).toString(16);
  const lines = [];

  s.rf.forEach((value, r) => { if (r > 0) lines.push(`reg ${r} ${hex(value)}`); });

  const used = new Set(sim.prog.words.keys());
  for (const {a} of sim.memlog) used.add(a);
  for (const address of used) if (!s.ecc[address]) lines.push(`mem ${hex(address)} ${hex(s.mem.get(address) || 0)}`);

  lines.push(`led ${hex(s.led)}`);
  lines.push(`uart ${Buffer.from(s.uart, 'latin1').toString('hex')}`);
  return lines;
}

// =============================================================================
// 4. The connection
// =============================================================================

const send = data => {
  let done = 0;
  while (done < data.length) done += fs.writeSync(1, data, done, data.length - done);
};

let program = null;                    // a program that is just being received
let missing = 0;                       // lines that are still to come
let seed    = null;                    // of the frame around it

function understand(line) {
  if (missing > 0) {
    program.push(line);
    if (--missing > 0) return null;
    const source = program.join('\n');
    return seed === null ? load('made by a sequence', source) : load(`made by UVM, number ${seed}`, random.around(source, seed));
  }
  const [word] = line.split(' ', 1);
  const rest   = line.slice(word.length + 1);

  if (word === 'source') { program = []; seed = null; missing = +rest; return null; }
  if (word === 'pieces') { program = []; [seed, missing] = rest.split(' ').map(Number); return null; }
  if (word === 'where')  return where(+rest);
  if (word === 'final')  return final();
  if (word === 'say')    { if (live) live.say(rest); return null; }
  if (word in LOAD)      return LOAD[word](rest);
  throw new Error(`I do not know "${line}"`);
}

let waiting = Buffer.alloc(0);

function work() {
  while (waiting.length > 0) {
    if (waiting[0] === 0x53) {                                      // the letter S
      if (waiting.length < REQUEST)      return;
      if (live && live.mustWait(work))   return;
      send(step(waiting));
      waiting = waiting.subarray(REQUEST);
      continue;
    }
    const end = waiting.indexOf(10);
    if (end < 0) return;
    const line = waiting.toString('latin1', 0, end);
    waiting = waiting.subarray(end + 1);

    let lines;
    try {
      lines = understand(line);
    } catch (error) {
      lines = [`error ${error.message}`];
    }
    if (lines) send(Buffer.from(lines.join('\n') + '\nend\n', 'latin1'));
  }
}

send(Buffer.from([...CSRS, ...SIGNALS].map(([name]) => `name ${name}\n`).join('') + 'end\n', 'latin1'));

process.stdin.on('data', data => { waiting = Buffer.concat([waiting, data]); work(); });
process.stdin.on('end',  () => { if (live) live.end(); else process.exit(0); });
