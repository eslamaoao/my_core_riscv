// -----------------------------------------------------------------------------
// File   : run.js
// Owner  : Eslam Ashraf
// Brief  : Runs the UVM tests, several at the same time, and makes the report
// -----------------------------------------------------------------------------
// Start it from the top folder of the repository:
//
//   node dv/run.js                    all tests, about 5 minutes
//   node dv/run.js full               many more random programs
//   node dv/run.js random reset       only the tests with these words in their name
//   node dv/run.js my.s               your own program
//   node dv/run.js list               the names of all tests
//   node dv/run.js live random_1      one test, and you watch it in the browser. "live my.s" and
//                                     "live page=21" (a program of the page) also work.
//
// Options, in any place:
//
//   seed=7      other random numbers. The same seed always gives the same tests.
//   jobs=2      how many simulators run at the same time, 4 is normal
//   uvm=high    write every finished instruction into the log
//
// Every test has its own folder in build/dv/tests with its log. The report with the results and
// the coverage is build/dv/report.html.
// -----------------------------------------------------------------------------

const fs      = require('fs');
const net     = require('net');
const {spawn} = require('child_process');
const {Simulator, OUT} = require('./simulators.js');
const {writeReport}    = require('./report.js');

// =============================================================================
// 1. What does the user want?
// =============================================================================

const settings = {seed: 1, jobs: 4, uvm: 'medium', page: '', port: 8750, open: 'yes'};
const words    = [];
for (const word of process.argv.slice(2)) {
  const [name, value] = word.split('=');
  if (name in settings && value) settings[name] = isNaN(value) ? value : +value;
  else                           words.push(word);
}
const own  = words.filter(word => word.endsWith('.s'));
const full = words.includes('full');
const live = words.includes('live');
const only = words.filter(word => !['full', 'list', 'live'].includes(word) && !own.includes(word));

// Each test has a folder in here. A live view has a place of its own, so you can run tests, or
// watch another one, at the same time.
const PLACE = live ? `${OUT}/live/${process.pid}` : `${OUT}/tests`;

// =============================================================================
// 2. The tests:  name, UVM test, its options, settings of the core
// =============================================================================

const TESTS = [];
const add   = (name, test, options = [], design = {}) => TESTS.push({name, test, options, design});
const range = count => Array.from({length: count}, (_, k) => k + 1);

// A core with more pipeline registers for the slow operations. The page knows only one number
// for all float operations, so the two latencies must be the same.
const FASTER = {MUL_LAT: 2, FPU_ADDMUL_LAT: 5, FPU_OTHERS_LAT: 5, FPU_DIVSQRT_CYCLES: 17};

if (own.length > 0) {
  add('own_program', 'rv_rt_file_test', [`+list=${list('own_program', own)}`]);
} else if (settings.page !== '') {
  add(`page_${settings.page}`, 'rv_rt_page_test', [`+first=${settings.page}`, '+count=1', '+max_cycles=100000']);
} else {
  const examples = ['fw/examples', 'tb/core/corner_cases', 'dv/tests/programs'];
  const files    = examples.flatMap(folder => fs.readdirSync(folder).filter(name => name.endsWith('.s')).map(name => `${folder}/${name}`));

  add('registers', 'rv_rt_register_test');
  for (const [first, count] of [[0, 13], [13, 7], [20, 6]]) add(`page_${first}`, 'rv_rt_page_test', [`+first=${first}`, `+count=${count}`]);
  add('programs', 'rv_rt_file_test', [`+list=${list('programs', files)}`]);
  add('programs_wild', 'rv_rt_file_test', [`+list=${list('programs_wild', files)}`, '+wild', '+max_cycles=2500']);
  for (const n of range(full ? 60 : 8)) add(`random_${n}`, 'rv_rt_random_test', [`+first=${1000 * n}`, '+count=4']);
  for (const n of range(full ? 20 : 3)) add(`hazard_${n}`, 'rv_rt_hazard_test', [`+first=${1000 * n}`, '+count=5']);
  for (const n of range(full ? 10 : 2)) add(`reset_${n}`,  'rv_rt_reset_test',  [`+first=${1000 * n}`]);
  for (const n of range(full ? 10 : 2)) add(`faster_core_${n}`, n % 2 ? 'rv_rt_random_test' : 'rv_rt_hazard_test', [`+first=${2000 * n}`, '+count=4'], FASTER);
}

// The programs of a test, one name in every line
function list(name, files) {
  fs.mkdirSync(`${PLACE}/${name}`, {recursive: true});
  const file = `${PLACE}/${name}/programs.txt`;
  fs.writeFileSync(file, files.map(f => f.replace(/\\/g, '/')).join('\n') + '\n');
  return file;
}

const chosen = TESTS.filter(({name}) => only.length === 0 || only.some(word => name.includes(word)));
if (live) chosen.splice(1);                                         // one is enough to watch

if (words.includes('list')) {
  for (const {name, test} of TESTS) console.log(`${name.padEnd(16)} ${test}`);
  process.exit(0);
}
if (chosen.length === 0) {
  console.log('no test has such a name. "node dv/run.js list" shows all of them.');
  process.exit(1);
}

// =============================================================================
// 3. Run them
// =============================================================================

async function main() {
  const simulator = new Simulator();
  const designs   = [...new Set(chosen.map(({design}) => JSON.stringify(design)))].map(JSON.parse);
  const start     = Date.now();
  const seconds   = () => Math.round((Date.now() - start) / 1000);

  if (live) {
    deleteOldViews();
    simulator.useFolder(PLACE);
    settings.port = await freePort(settings.port);
  }
  await simulator.compile(designs);
  console.log(`${simulator.name}: compiled in ${seconds()} s, now running ${chosen.length} tests`);

  if (live) openBrowser(`http://localhost:${settings.port}`);
  const queue  = chosen.slice();
  const worker = async () => { while (queue.length > 0) await runTest(simulator, queue.shift()); };
  await Promise.all(Array.from({length: settings.jobs}, worker));

  if (live) process.exit(0);
  const failed = chosen.filter(test => !test.passed);
  const report = writeReport({tests: chosen, simulator: simulator.name, seed: settings.seed, seconds: seconds()});
  console.log(`\ncoverage: ${report.covered} of ${report.possible} bins, ${(100 * report.covered / report.possible).toFixed(1)} %`);
  console.log(`report:   ${report.file}`);
  console.log(failed.length === 0 ? `ALL ${chosen.length} TESTS PASSED in ${seconds()} s`
                                  : `${failed.length} OF ${chosen.length} TESTS FAILED: ${failed.map(test => test.name).join(', ')}`);
  process.exit(failed.length === 0 ? 0 : 1);
}

async function runTest(simulator, test) {
  const folder = `${PLACE}/${test.name}`;
  const start  = Date.now();
  fs.mkdirSync(folder, {recursive: true});
  for (const file of ['coverage.txt', 'vsim.log']) fs.rmSync(`${folder}/${file}`, {force: true});

  const {ended, log} = await simulator.run(test.test, {
    design:  test.design,
    seed:    settings.seed * 100 + TESTS.indexOf(test),
    options: [...test.options, `+coverage=${folder}/coverage.txt`, `+UVM_VERBOSITY=UVM_${String(settings.uvm).toUpperCase()}`,
              ...(live ? [`+live=${settings.port}`] : [])],
    log:     `${folder}/vsim.log`,
    limit:   live ? 1e6 : 600,
    live,
    until:   live ? pageIsClosed() : null,
  });

  if (live) return console.log('the live view was closed');

  // A test only passes if it says so, and if nothing else complains
  const numbers = log.match(/\[SCOREBOARD\] (\d+) programs, (\d+) clock cycles, (\d+) instructions/) || [0, 0, 0, 0];
  const errors  = log.split('\n').filter(line => /UVM_(ERROR|FATAL) [^:]|\*\* (Error|Fatal)/.test(line)).map(line => line.replace(/^# /, '').trim());
  test.passed       = ended && log.includes('[RESULT] TEST PASSED') && errors.length === 0;
  test.errors       = ended ? errors : [...errors, 'the simulator was stopped or did not end in the right way'];
  test.log          = log;
  test.folder       = folder;
  test.seconds      = Math.round((Date.now() - start) / 1000);
  test.programs     = +numbers[1];
  test.cycles       = +numbers[2];
  test.instructions = +numbers[3];
  console.log(`${test.passed ? 'passed' : 'FAILED'}  ${test.name.padEnd(16)} ${String(test.seconds).padStart(4)} s  ${test.programs} programs, ${test.cycles} clock cycles`);
  if (!test.passed) console.log('        ' + (test.errors[0] || 'no result in the log').slice(0, 300) + `\n        ${folder}/vsim.log`);
}

// =============================================================================
// 4. The live view
// =============================================================================

const wait = ms => new Promise(done => setTimeout(done, ms));

function openBrowser(address) {
  console.log(`the simulator waits for you in the browser: ${address}\nclose the tab to end it`);
  if (settings.open === 'yes') spawn('cmd', ['/c', 'start', '', address], {stdio: 'ignore', detached: true}).unref();
}

// The folders of views that somebody has closed. The name of a folder is the number of its process.
function deleteOldViews() {
  const all     = `${OUT}/live`;
  const running = pid => { try { process.kill(pid, 0); return true; } catch (error) { return false; } };

  if (!fs.existsSync(all)) return;
  for (const old of fs.readdirSync(all).filter(name => !running(+name))) {
    try { fs.rmSync(`${all}/${old}`, {recursive: true, force: true}); } catch (error) { /* its simulator still ends */ }
  }
}

function freePort(port) {
  return new Promise(done => {
    const test = net.createServer();
    test.once('error', () => done(freePort(port + 1)));
    test.listen(port, '127.0.0.1', () => test.close(() => done(port)));
  });
}

// ModelSim can need minutes to end after somebody has closed the browser. So run() stops it when
// the page does not answer any more.
async function pageIsClosed() {
  const answers = () => fetch(`http://127.0.0.1:${settings.port}/adapter.js`).then(() => true, () => false);

  while (!await answers()) await wait(500);                         // the simulator starts
  while (await answers())  await wait(1000);
}

main();
