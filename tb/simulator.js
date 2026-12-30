// -----------------------------------------------------------------------------
// File   : simulator.js
// Owner  : Eslam Ashraf
// Brief  : Finds Questa or ModelSim and runs programs. Used by run.js and planted_bugs.js.
// -----------------------------------------------------------------------------

const {spawn, spawnSync} = require('child_process');
const fs   = require('fs');
const os   = require('os');
const path = require('path');

// All testbenches, in compile order
const BENCHES = [
  'tb/id/riscv_opcodes_pkg.sv', 'tb/id/id_ref_pkg.sv', 'tb/id/id_stage_sva.sv',
  'tb/id/tb_id_golden.sv', 'tb/id/tb_id_stage.sv', 'tb/id/tb_id_decoder.sv',
  'tb/common/tb_ecc.sv', 'tb/common/tb_pmp.sv', 'tb/if/tb_if_rvc.sv', 'tb/if/tb_if_icache.sv',
  'tb/ex/tb_ex_fpu.sv', 'tb/ex/tb_ex_muldiv.sv', 'tb/bus/tb_obi_to_ahb.sv', 'tb/irq/tb_clic.sv',
  'tb/core/rv_rt_sva.sv', 'tb/core/tb_bus_model.sv', 'tb/core/tb_core_golden.sv', 'tb/core/tb_boot.sv'];

// Questa is used if SALT_LICENSE_SERVER names its licence server or file, otherwise ModelSim
const QUESTAS = process.env.SALT_LICENSE_SERVER ? [process.env.QUESTA, 'D:/win64', 'D:/quarts/questa_fse/win64'] : [];
const PLACES = [...QUESTAS, process.env.MODELSIM, 'C:/altera/13.0sp1/modelsim_ase/win32aloem', 'C:/intelFPGA/20.1/modelsim_ase/win32aloem'];
const folder = PLACES.find(place => place && fs.existsSync(path.join(place, 'vsim.exe'))) || '';
const questa = QUESTAS.includes(folder);
const tool   = name => folder ? path.join(folder, name + '.exe') : name;

// Licence variables of other tools only confuse them. ModelSim Starter needs none at all.
const env = {...process.env};
if (questa || folder.includes('modelsim_ase')) { delete env.LM_LICENSE_FILE; delete env.MGLS_LICENSE_FILE; }

if (!fs.existsSync('rtl/rv_rt.f')) {
  console.log('STOPPED: start this from the top folder of the repository');
  process.exit(1);
}

// Runs a program and waits. If it does not work, everything stops.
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

// Starts a program and goes on. The result comes later.
function run(program, args, cwd = '.') {
  return new Promise(done => {
    let output = '';
    const child = spawn(program, args.map(String), {env, cwd});
    child.stdout.on('data', text => { output += text; });
    child.stderr.on('data', text => { output += text; });
    child.on('error', error => done({ok: false, output: String(error)}));
    child.on('close', code => done({ok: code === 0, output}));
  });
}

// Does the work for every item, several at the same time
async function forAll(items, jobs, work) {
  const queue  = items.slice();
  const worker = async () => { while (queue.length > 0) await work(queue.shift()); };
  await Promise.all(Array.from({length: Math.max(1, Math.min(jobs, os.cpus().length - 2))}, worker));
}

// Options for the compiler. Files are included with their path from the top folder.
const COMPILE = ['-sv', '-quiet', '+incdir+' + path.resolve('.').replace(/\\/g, '/')];

// Questa forbids that a testbench writes into a register that the design writes in always_ff (message
// 7061). Our testbenches do it on purpose: they load a program before it starts. So the message is
// off for the tests, and checkDesign() first looks at the design alone, with the message on.
// 13314 only says how Questa reads "input logic".
const START = questa ? ['-suppress', '7061,13314'] : [];
const checkDesign = library => questa && must(tool('vopt'), ['-quiet', '-suppress', '13314', '-work', library, 'rv_rt_top', '-o', 'design_alone']);

// The simulator runs until the end of the test and then stops
const UNTIL_END = ['-do', 'onbreak {resume}; run -all; quit -f'];

// A test only passes if it says so in its last line
const passed = (bench, text) => text.includes(`${bench}: PASSED`) && !/\*\* (Error|Fatal)/.test(text);

module.exports = {questa, checkDesign, START, BENCHES, COMPILE, UNTIL_END, tool, must, run, forAll, passed};
