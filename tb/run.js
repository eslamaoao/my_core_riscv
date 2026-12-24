// -----------------------------------------------------------------------------
// File   : run.js
// Owner  : Eslam Ashraf
// Brief  : Compiles the design and runs all tests, several at the same time
// -----------------------------------------------------------------------------
// Start it from the top folder of the repository:
//
//   node tb/run.js                  all tests, about 2 minutes
//   node tb/run.js full             many more random tests, about 20 minutes
//   node tb/run.js my.s             only your own program: the core against the HTML
//   node tb/run.js fpu clic         only the tests with these words in their name
//
// It needs Node.js and ModelSim or Questa. The free ModelSim Starter Edition is enough.
// If it is not in the usual place, tell where it is:
//
//   $env:MODELSIM = "C:\path\to\win32aloem"
//
// Every test writes its log to build/sim. The last line says how many tests failed.
// -----------------------------------------------------------------------------

const {spawn, spawnSync} = require('child_process');
const fs   = require('fs');
const os   = require('os');
const path = require('path');

const OUT = 'build/sim';
const LIB = OUT + '/work';

// -----------------------------------------------------------------------------
// Where is the simulator?
// -----------------------------------------------------------------------------

const PLACES = [process.env.MODELSIM, 'C:/altera/13.0sp1/modelsim_ase/win32aloem', 'C:/intelFPGA/20.1/modelsim_ase/win32aloem'];
const folder = PLACES.find(place => place && fs.existsSync(path.join(place, 'vsim.exe'))) || '';
const tool   = name => folder ? path.join(folder, name + '.exe') : name;

// The free edition needs no licence. A licence variable of another tool only confuses it.
const env = {...process.env};
if (folder.includes('modelsim_ase')) { delete env.LM_LICENSE_FILE; delete env.MGLS_LICENSE_FILE; }

function must(program, args) {
  const result = spawnSync(program, args, {env, encoding: 'utf8', maxBuffer: 1 << 28});
  const output = (result.stdout || '') + (result.stderr || '');
  if (result.error || result.status !== 0) {
    console.log(result.error ? String(result.error) : output);
    console.log('STOPPED: this did not work: ' + [path.basename(program), ...args].join(' ').slice(0, 200));
    process.exit(1);
  }
  return output;
}

// -----------------------------------------------------------------------------
// The tests:  name, testbench, how to make its input, options for the simulator
// -----------------------------------------------------------------------------

const args   = process.argv.slice(2);
const full   = args.includes('full');
const own    = args.find(word => word.endsWith('.s'));
const words  = args.filter(word => word !== 'full' && word !== own);
const file   = name => `${OUT}/${name}.txt`;
const range  = count => Array.from({length: count}, (_, i) => i + 1);

const core = (name, input, options = []) =>
  [name, 'tb_core_golden', ['tb/core/golden_core.js', file(name), ...input], [`+golden=${file(name)}`, ...options]];

const TESTS = own ? [core('own_program', [own])] : [
  // The whole core against the HTML core explorer
  core('core_page', []),
  core('core_corner_cases', ['tb/core/corner_cases']),
  core('core_hello',     ['fw/examples/hello.s']),
  core('core_filter',    ['fw/examples/filter.s']),
  core('core_interrupt', ['fw/examples/interrupt.s']),
  ...range(full ? 60 : 6).map(seed => core(`core_random_${seed}`, ['random', seed, full ? 25 : 12])),
  ...range(full ? 6 : 2).map(seed => [seed, seed % 2 ? 2 : 5]).map(([seed, lat]) =>
    core(`core_more_registers_${seed}`, ['random', 100 + seed, 10, 'mulLat=2', `fpuLat=${lat}`, 'fdivCycles=17'],
      ['-gMUL_LAT=2', `-gFPU_ADDMUL_LAT=${lat}`, `-gFPU_OTHERS_LAT=${lat}`, '-gFPU_DIVSQRT_CYCLES=17'])),

  // From reset to the first program, with the real boot ROM file
  ['boot', 'tb_boot', ['fw/asm.js', 'fw/boot/image_example.s', `${OUT}/flash.hex`, 'FLASH'], []],

  // Single stages and blocks
  ['id_golden', 'tb_id_golden', ['tb/id/golden.js', file('id_golden')], [`+golden=${file('id_golden')}`]],
  ...range(full ? 6 : 2).map(seed => [`id_stage_${seed}`, 'tb_id_stage', null, ['-sv_seed', seed, '+cycles=30000']]),
  ...(full ? range(21).map(slice => [`id_decoder_${slice}`, 'tb_id_decoder', null, [`+slice=${slice - 1}`, '+slices=21']])
           : [['id_decoder', 'tb_id_decoder', null, ['+slice=5', '+slices=63']]]),
  ...range(full ? 20 : 3).map(seed => [`ex_fpu_${seed}`, 'tb_ex_fpu', ['tb/ex/fpu_ref.js', file(`ex_fpu_${seed}`), 20000, seed], [`+vectors=${file(`ex_fpu_${seed}`)}`]]),
  ['ex_muldiv', 'tb_ex_muldiv', null, []],
  ['if_rvc', 'tb_if_rvc', ['tb/common/page_ref.js', 'rvc', file('if_rvc')], [`+vectors=${file('if_rvc')}`]],
  ['if_icache', 'tb_if_icache', null, []],
  ['pmp', 'tb_pmp', ['tb/common/page_ref.js', 'pmp', file('pmp'), 60000], [`+vectors=${file('pmp')}`]],
  ['ecc', 'tb_ecc', null, []],
  ['bus_bridge', 'tb_obi_to_ahb', null, []],
  ['clic', 'tb_clic', null, []],
].filter(([name]) => words.length === 0 || words.some(word => name.includes(word)));

// -----------------------------------------------------------------------------
// Compile
// -----------------------------------------------------------------------------

const BENCHES = [
  'tb/id/riscv_opcodes_pkg.sv', 'tb/id/id_ref_pkg.sv', 'tb/id/id_stage_sva.sv',
  'tb/id/tb_id_golden.sv', 'tb/id/tb_id_stage.sv', 'tb/id/tb_id_decoder.sv',
  'tb/common/tb_ecc.sv', 'tb/common/tb_pmp.sv', 'tb/if/tb_if_rvc.sv', 'tb/if/tb_if_icache.sv',
  'tb/ex/tb_ex_fpu.sv', 'tb/ex/tb_ex_muldiv.sv', 'tb/bus/tb_obi_to_ahb.sv', 'tb/irq/tb_clic.sv',
  'tb/core/rv_rt_sva.sv', 'tb/core/tb_bus_model.sv', 'tb/core/tb_core_golden.sv', 'tb/core/tb_boot.sv'];

if (!fs.existsSync('rtl/rv_rt.f')) {
  console.log('STOPPED: start this from the top folder of the repository');
  process.exit(1);
}
fs.mkdirSync(OUT, {recursive: true});
if (!fs.existsSync(LIB)) must(tool('vlib'), [LIB]);
must(tool('vlog'), ['-sv', '-quiet', '-work', LIB, '-f', 'rtl/rv_rt.f', ...BENCHES]);
console.log(`compiled, now running ${TESTS.length} tests`);

// -----------------------------------------------------------------------------
// Run
// -----------------------------------------------------------------------------

const JOBS   = Math.max(1, Math.min(6, os.cpus().length - 2));
const queue  = TESTS.slice();
const failed = [];

function run(program, options) {
  return new Promise(done => {
    let output = '';
    const child = spawn(program, options.map(String), {env});
    child.stdout.on('data', text => { output += text; });
    child.stderr.on('data', text => { output += text; });
    child.on('error', error => done({ok: false, output: String(error)}));
    child.on('close', code => done({ok: code === 0, output}));
  });
}

async function runTest([name, bench, input, options]) {
  const begin = Date.now();
  const log   = `${OUT}/${name}.log`;
  fs.rmSync(log, {force: true});

  let result = input ? await run(process.execPath, input) : {ok: true};
  if (result.ok) {
    result = await run(tool('vsim'), ['-c', '-quiet', '-lib', LIB, '-wlf', `${OUT}/${name}.wlf`, '-l', log, ...options, bench,
                                      '-do', 'onbreak {resume}; run -all; quit -f']);
  }

  // A test only passes if it says so in its last line
  const text  = fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : result.output;
  const ok    = text.includes(`${bench}: PASSED`) && !/\*\* (Error|Fatal)/.test(text);
  const about = (text.match(new RegExp(`# ${bench}: (?!PASSED|FAILED)(.*)`)) || ['', ''])[1].trim();

  console.log(`${ok ? 'PASSED' : 'FAILED'}  ${name.padEnd(24)} ${String(Math.round((Date.now() - begin) / 1000)).padStart(4)} s   ${about}`);
  if (!ok) {
    failed.push(name);
    console.log(text.split('\n').filter(line => /MISMATCH|ERROR|Error|Fatal|golden |^ID |cannot/.test(line)).slice(0, 12).map(line => '        ' + line).join('\n'));
  }
}

async function worker() {
  while (queue.length > 0) await runTest(queue.shift());
}

Promise.all(range(JOBS).map(worker)).then(() => {
  console.log(failed.length === 0 ? `ALL ${TESTS.length} TESTS PASSED` : `${failed.length} OF ${TESTS.length} TESTS FAILED: ${failed.join(', ')}`);
  process.exit(failed.length);
});
