// -----------------------------------------------------------------------------
// File   : simulators.js
// Owner  : Eslam Ashraf
// Brief  : Compiles and starts the UVM testbench, in ModelSim or in Questa
// -----------------------------------------------------------------------------
//                       ModelSim Starter 10.1d     Questa Sim 2026.3, or Questa Starter 2024.3
//   price               free                       needs a licence (the Starter: a free one)
//   UVM                 1.1c, without its C part   1.2, complete
//   random numbers      throw_dice() functions     constraint solver
//
// Questa is used if SALT_LICENSE_SERVER names its licence server or file, otherwise ModelSim. If a program
// is not in the usual place, set MODELSIM or QUESTA to the folder with vsim.exe.
// -----------------------------------------------------------------------------

const {spawn, spawnSync} = require('child_process');
const fs   = require('fs');
const path = require('path');

const TOP = 'rv_rt_tb_top';
const OUT = 'build/dv';

const find = (name, places) => places.find(place => place && fs.existsSync(path.join(place, name)));

const MODELSIM = find('vsim.exe', [process.env.MODELSIM, 'C:/altera/13.0sp1/modelsim_ase/win32aloem', 'C:/intelFPGA/20.1/modelsim_ase/win32aloem']);
const QUESTA   = find('vsim.exe', [process.env.QUESTA, 'D:/win64', 'D:/quarts/questa_fse/win64', 'C:/intelFPGA_lite/24.1std/questa_fse/win64', 'C:/altera_lite/25.1std/questa_fse/win64']);

// The C compiler for the bridge to the page. Questa Sim comes without one, so take the one of the Starter.
const GCC      = '../gcc-7.4.0-mingw64vc16/bin/gcc.exe';
const gccOf    = folder => path.join(find(GCC, [folder, 'D:/quarts/questa_fse/win64', 'C:/intelFPGA_lite/24.1std/questa_fse/win64', 'C:/altera_lite/25.1std/questa_fse/win64']) || folder, GCC);

// Licence variables of other tools only confuse them. ModelSim Starter needs none at all.
const env = {...process.env};
delete env.LM_LICENSE_FILE;
delete env.MGLS_LICENSE_FILE;

const SIMULATORS = {
  modelsim: folder => {
    const home = path.dirname(folder), uvm = home + '/verilog_src/uvm-1.1c/src';
    return {
      name:       'ModelSim', folder,
      gcc:        home + '/gcc-4.2.1-mingw32vc9/bin/gcc.exe',
      uvmLibrary: OUT + '/modelsim/uvm',
      uvmSource:  uvm,
      compileUvm: ['-suppress', '2186', '+define+UVM_NO_DPI', uvm + '/uvm_pkg.sv'],
      options:    ['-suppress', '2186,2181,2244', '+define+UVM_NO_DPI'],
      start:      ['+UVM_NO_RELNOTES'],
      optimize:   false,
    };
  },
  questa: folder => {
    const home = path.dirname(folder);
    return {
      name:       'Questa', folder,
      gcc:        gccOf(folder),
      uvmLibrary: home + '/uvm-1.2',                                  // already compiled
      uvmSource:  home + '/verilog_src/uvm-1.2/src',
      options:    ['-suppress', '13314', '+define+HAS_SOLVER'],
      start:      ['-sv_lib', home + '/uvm-1.2/win64/uvm_dpi'],
      optimize:   true,
    };
  },
};

function choose() {
  if (QUESTA && process.env.SALT_LICENSE_SERVER) return SIMULATORS.questa(QUESTA);
  if (MODELSIM)                                  return SIMULATORS.modelsim(MODELSIM);
  console.log('STOPPED: no simulator found. See dv/README.md.');
  process.exit(1);
}

// In the live view the testbench stops the simulation while it waits for the browser. These
// commands for the simulator let it go on: 1 ms later if it was busy, and up to 50 ms later if
// nothing has happened for a while. At the end of the test, $finish leaves the simulator.
const WITH_PAUSES = `
  onbreak {resume}
  run -all
  set pause 1
  while {1} {
    after $pause
    set before $now
    if {[catch {run -continue}]} {quit -f}
    if {$now != $before} {set pause 1} elseif {$pause < 50} {incr pause $pause}
  }`.trim().replace(/\n\s*/g, '; ').replace(/\{; /g, '{').replace(/; \}/g, '}');

// The names in a list of files
const files = list => fs.readFileSync(list, 'utf8').split(/\r?\n/).map(line => line.replace(/\/\/.*/, '').trim()).filter(line => line);

const slashes = name => path.resolve(name).replace(/\\/g, '/');

class Simulator {
  constructor() {
    Object.assign(this, choose());
    this.out     = `${OUT}/${this.name.toLowerCase()}`;
    this.library = this.out + '/work';
    this.tool    = name => path.join(this.folder, name + '.exe');
  }

  // Runs a program. If it does not work, everything stops.
  must(program, args) {
    return new Promise(done => {
      let output = '';
      const child = spawn(program, args, {env});
      const stop  = reason => {
        console.log(`${reason}\nSTOPPED: this did not work: ${[path.basename(program), ...args].join(' ').slice(0, 200)}`);
        process.exit(1);
      };
      child.stdout.on('data', text => { output += text; });
      child.stderr.on('data', text => { output += text; });
      child.on('error', error => stop(String(error)));
      child.on('close', code => { if (code === 0) done(); else stop(output); });
    });
  }

  // Compiles into another folder, so that several designs can be tested at the same time
  useFolder(folder) {
    this.out     = folder;
    this.library = folder + '/work';
  }

  // "designs" are the settings of the core that the tests need, for example {MUL_LAT: 2}.
  // "rtl" is the folder with the design. dv/planted_bugs.js has its own copy of it.
  async compile(designs, rtl = 'rtl') {
    fs.mkdirSync(this.out, {recursive: true});
    if (this.compileUvm && !fs.existsSync(this.uvmLibrary)) {
      console.log('compiling the UVM library, only the first time');
      await this.must(this.tool('vlib'), [this.uvmLibrary]);
      await this.must(this.tool('vlog'), ['-sv', '-quiet', '-work', this.uvmLibrary, '+incdir+' + this.uvmSource, ...this.compileUvm]);
    }
    if (!fs.existsSync(this.library)) await this.must(this.tool('vlib'), [this.library]);
    await this.must(this.gcc, ['-Wall', '-O2', '-shared', '-o', this.out + '/html_model.dll', 'dv/model/html_model_dpi.c']);
    await this.must(this.tool('vlog'), ['-sv', '-quiet', ...this.options, '+incdir+' + slashes('.'), '+incdir+' + this.uvmSource,
      '-L', this.uvmLibrary, '-work', this.library, ...files('rtl/rv_rt.f').map(file => file.replace(/^rtl/, rtl)), '-f', 'dv/rv_rt_dv.f']);
    await this.elaborate(designs);
  }

  // Compiles only one file again. "other" is a simulator that has compiled everything before.
  async recompile(other, file) {
    fs.mkdirSync(this.out, {recursive: true});
    fs.cpSync(other.library, this.library, {recursive: true});
    fs.copyFileSync(other.out + '/html_model.dll', this.out + '/html_model.dll');
    await this.must(this.tool('vlog'), ['-sv', '-quiet', ...this.options, '-L', this.uvmLibrary, '-work', this.library, file]);
    await this.elaborate([{}]);
  }

  // Questa makes a fast version of the design first
  async elaborate(designs) {
    if (this.optimize) {
      for (const design of designs) {
        await this.must(this.tool('vopt'), ['-quiet', '-suppress', '13314', '-work', this.library, '-L', this.library, '-L', this.uvmLibrary,
          TOP, ...this.settings(design), '-o', this.optimized(design)]);
      }
    }
  }

  settings(design)  { return Object.entries(design).map(([name, value]) => `-g${name}=${value}`); }
  optimized(design) { return ['optimized', ...Object.values(design)].join('_'); }

  // Starts one test. The answer comes when it is over: {ended, log}. "limit" is the longest time in
  // seconds. "until" is a promise: the simulator is not needed any more.
  run(test, {design = {}, seed = 1, options = [], log, limit = 600, live = false, until = null}) {
    const what = this.optimize ? [this.optimized(design)] : [...this.settings(design), TOP];
    const args = ['-c', '-quiet', '-l', log, '-lib', this.library, '-L', this.uvmLibrary, '-sv_lib', this.out + '/html_model',
      ...this.start, '-sv_seed', String(seed), ...what, `+UVM_TESTNAME=${test}`, ...options,
      '-do', live ? WITH_PAUSES : 'onbreak {quit -f}; run -all; quit -f'];

    return new Promise(done => {
      const child = spawn(this.tool('vsim'), args, {env, stdio: 'ignore'});
      const stop  = () => spawnSync('taskkill', ['/T', '/F', '/PID', String(child.pid)]);
      const timer = setTimeout(stop, limit * 1000);
      if (until) until.then(stop);
      child.on('close', code => {
        clearTimeout(timer);
        done({ended: code === 0, log: fs.existsSync(log) ? fs.readFileSync(log, 'latin1') : ''});
      });
    });
  }
}

module.exports = {Simulator, OUT};
