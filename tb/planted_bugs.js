// -----------------------------------------------------------------------------
// File   : planted_bugs.js
// Owner  : Eslam Ashraf
// Brief  : Tests the tests: puts one bug at a time into a copy of the design and looks
//          whether a test finds it
// -----------------------------------------------------------------------------
//   node tb/run.js                      first: it makes the files that the tests need
//   node tb/planted_bugs.js             all bugs, about 25 minutes
//   node tb/planted_bugs.js 3 17        only these two
//
// Some of these changes are harmless. They remove a second safety net, and another part of
// the design still prevents the problem. The list says why. Every other bug must be found.
// If one is not, a test is missing.
//
// The files of the design are not changed. The copies are in build/bugs, and are deleted
// afterwards.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const os   = require('os');
const path = require('path');
const {START, BENCHES, COMPILE, UNTIL_END, tool, must, run, forAll, passed} = require('./simulator.js');
const BUGS = require('./bug_list.js');

const full = name => path.resolve(name).replace(/\\/g, '/');
const OUT  = full(`build/bugs/${process.pid}`);                    // a new folder for every run
const MADE = full('build/sim');

// -----------------------------------------------------------------------------
// The tests, the fast ones first. A bug is found when one of them fails.
// -----------------------------------------------------------------------------

const BLOCK_TESTS = {
  if_icache:  ['tb_if_icache'],
  id_stage:   ['tb_id_stage', '+cycles=30000'],
  ex_fpu:     ['tb_ex_fpu', `+vectors=${OUT}/ex_fpu.txt`],
  ex_muldiv:  ['tb_ex_muldiv'],
  bus_bridge: ['tb_obi_to_ahb'],
  clic:       ['tb_clic'],
  ecc:        ['tb_ecc'],
  pmp:        ['tb_pmp', `+vectors=${MADE}/pmp.txt`],
};

const CORE_TESTS = ['core_corner_cases', 'core_page', ...[1, 2, 3, 4, 5, 6].map(seed => `core_random_${seed}`)];

for (const name of ['pmp', ...CORE_TESTS]) {
  if (!fs.existsSync(`${MADE}/${name}.txt`)) {
    console.log(`STOPPED: ${name}.txt is missing. Run "node tb/run.js" first.`);
    process.exit(1);
  }
}
fs.mkdirSync(OUT, {recursive: true});
must(process.execPath, ['tb/ex/fpu_ref.js', `${OUT}/ex_fpu.txt`, 6000, 5].map(String));

// -----------------------------------------------------------------------------
// Plant one bug and run the tests until one of them fails
// -----------------------------------------------------------------------------

const missed = [];
let   found  = 0;

// Windows sometimes keeps a folder busy after the program in it has ended. That is no
// reason to stop.
function clear(folder) {
  try {
    fs.rmSync(folder, {recursive: true, force: true, maxRetries: 5, retryDelay: 200});
  } catch (error) {
    console.log(`could not delete ${folder}`);
  }
}

async function plant(number) {
  const [file, text, bug, block, harmless] = BUGS[number];
  const folder = `${OUT}/${number}`;
  const target = `${folder}/rtl/${file}.sv`;
  const report = result => console.log(`${String(number).padStart(3)}  ${file.padEnd(24)} ${result}`);

  fs.cpSync('rtl', `${folder}/rtl`, {recursive: true});

  const design = fs.readFileSync(target, 'utf8').replace(/\r\n/g, '\n');
  if (!design.includes(text)) {
    missed.push(number);
    return report('THIS TEXT IS NOT IN THE DESIGN: ' + text);
  }
  fs.writeFileSync(target, design.replace(text, () => bug));

  await run(tool('vlib'), ['work'], folder);
  const compiled = await run(tool('vlog'), [...COMPILE, '-work', 'work', '-f', 'rtl/rv_rt.f', ...BENCHES.map(full)], folder);
  if (!compiled.ok) {
    missed.push(number);
    return report('DOES NOT COMPILE');
  }

  const tests = [...(block ? [[block, ...BLOCK_TESTS[block]]] : []),
                 ...CORE_TESTS.map(name => [name, 'tb_core_golden', `+golden=${MADE}/${name}.txt`])];
  let winner = null;
  for (const [name, bench, ...options] of tests) {
    const {output} = await run(tool('vsim'), ['-c', '-quiet', ...START, '-lib', 'work', ...options, bench, ...UNTIL_END], folder);
    if (!passed(bench, output)) { winner = name; break; }
  }
  clear(folder);

  if (winner) {
    found++;
    report('found by ' + winner);
  } else if (harmless) {
    report('harmless: ' + harmless);
  } else {
    missed.push(number);
    report('NOT FOUND: ' + text);
  }
}

os.setPriority(os.constants.priority.PRIORITY_BELOW_NORMAL);     // the simulators get it too

const wanted  = process.argv.slice(2).map(Number);
const numbers = wanted.length > 0 ? wanted : BUGS.map((_, number) => number);

forAll(numbers, 4, plant).then(() => {
  clear(OUT);
  console.log(`${found} of ${numbers.length} bugs found, ${numbers.length - found - missed.length} harmless, ${missed.length} missed ${missed.join(' ')}`);
  process.exit(missed.length);
});
