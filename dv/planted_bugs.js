// -----------------------------------------------------------------------------
// File   : planted_bugs.js
// Owner  : Eslam Ashraf
// Brief  : Tests the UVM environment: does it find bugs that we put in ourselves?
// -----------------------------------------------------------------------------
//   node dv/planted_bugs.js             all bugs, about 30 minutes
//   node dv/planted_bugs.js 3 17        only these two
//
// The list is tb/bug_list.js. For each bug the script makes a copy of the design in build/dv/bugs,
// puts the bug in, and runs the UVM tests until one of them fails.
//
// 78 of the 89 bugs are found, and 8 are harmless. UVM can not reach the other three, because the
// page does not know such errors: 10 (parity in the instruction cache), 11 (an error of the
// flash) and 83 (an error in the first half of a store with two transfers). The tests of the
// single blocks in tb/ find them.
//
// To save time, a bug that has a test of its own in tb/ gets only the first three UVM tests here,
// and a harmless one gets only the first.
// -----------------------------------------------------------------------------

const fs = require('fs');
const os = require('os');
const {Simulator, OUT} = require('./simulators.js');
const BUGS = require('../tb/bug_list.js');

const BUG_FOLDER = `${OUT}/bugs/${process.pid}`;                   // a new one for every run
const list       = `${BUG_FOLDER}/programs.txt`;
fs.mkdirSync(BUG_FOLDER, {recursive: true});
fs.writeFileSync(list, ['tb/core/corner_cases', 'dv/tests/programs', 'fw/examples'].flatMap(folder =>
  fs.readdirSync(folder).filter(name => name.endsWith('.s')).map(name => `${folder}/${name}`)).join('\n') + '\n');

// The fastest way to a bug first
const TESTS = [
  ['programs',      'rv_rt_file_test',     [`+list=${list}`]],
  ['programs_wild', 'rv_rt_file_test',     [`+list=${list}`, '+wild', '+max_cycles=2500']],
  ['hazard',        'rv_rt_hazard_test',   ['+first=1', '+count=6']],
  ['page',          'rv_rt_page_test',     []],
  ['random',        'rv_rt_random_test',   ['+first=1', '+count=10']],
  ['registers',     'rv_rt_register_test', []],
  ['reset',         'rv_rt_reset_test',    ['+first=1']],
  ['random_2',      'rv_rt_random_test',   ['+first=101', '+count=10']],
];

const missed = [];
let   found  = 0;

// Windows sometimes keeps a folder busy after the program in it has ended. That is no reason to
// stop.
function clear(folder) {
  try {
    fs.rmSync(folder, {recursive: true, force: true, maxRetries: 5, retryDelay: 200});
  } catch (error) {
    console.log(`could not delete ${folder}`);
  }
}

async function plant(number, whole) {
  const [file, text, bug, block, harmless] = BUGS[number];
  const folder = `${BUG_FOLDER}/${number}`;
  const target = `${folder}/rtl/${file}.sv`;
  const start  = Date.now();
  const report = result => console.log(`${String(number).padStart(3)}  ${file.padEnd(24)} ${result}  (${Math.round((Date.now() - start) / 1000)} s)`);

  fs.cpSync('rtl', `${folder}/rtl`, {recursive: true});
  const design = fs.readFileSync(target, 'utf8').replace(/\r\n/g, '\n');
  if (!design.includes(text)) { missed.push(number); return report('THIS TEXT IS NOT IN THE DESIGN: ' + text); }
  fs.writeFileSync(target, design.replace(text, () => bug));

  // Many files use a package, so then everything has to be compiled again.
  const simulator = new Simulator();
  simulator.useFolder(folder);
  if (file.endsWith('_pkg')) await simulator.compile([{}], `${folder}/rtl`);
  else                       await simulator.recompile(whole, target);

  let winner = null;
  for (const [name, test, options] of TESTS.slice(0, harmless ? 1 : block ? 3 : TESTS.length)) {
    const {log} = await simulator.run(test, {seed: 1, options: [...options, '+stop'], log: `${folder}/vsim.log`, limit: 400});
    if (!log.includes('[RESULT] TEST PASSED') || /UVM_(ERROR|FATAL) [^:]|\*\* (Error|Fatal)/.test(log)) {
      const [, program, where] = log.match(/\[SCOREBOARD\] (.+?), (cycle \d+|after the program)/) || [];
      const [, , message = ''] = log.match(/(\*\* (?:Error|Fatal): |UVM_(?:ERROR|FATAL) [^:]*\] )(.*)/) || [];
      winner = `${name}: ${program ? `${program}, ${where}` : message.trim().slice(0, 90) || 'no result'}`;
      break;
    }
  }
  clear(folder);

  if (winner)        { found++; report('found by ' + winner); }
  else if (harmless) { report('harmless: ' + harmless); }
  else               { missed.push(number); report(block ? `not found here, only by the test of the block: ${block}` : 'NOT FOUND: ' + text); }
}

async function main() {
  os.setPriority(os.constants.priority.PRIORITY_BELOW_NORMAL);     // the simulators get it too
  const wanted = process.argv.slice(2).map(Number);
  const queue  = wanted.length > 0 ? wanted : BUGS.map((_, number) => number);
  const total  = queue.length;

  const whole = new Simulator();
  await whole.compile([{}]);                                       // the design as it is

  const worker = async () => { while (queue.length > 0) await plant(queue.shift(), whole); };
  await Promise.all(Array.from({length: 4}, worker));
  clear(BUG_FOLDER);
  console.log(`${found} of ${total} bugs found, ${total - found - missed.length} harmless, ${missed.length} not found: ${missed.join(' ')}`);
}

main();
