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
// This script takes the model out of the page and runs it without a browser. Nothing
// is copied, so a change in the page also changes the test.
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
const vm   = require('vm');

// =============================================================================
// 1. Take the model out of the page
// =============================================================================

const PAGE = path.join(__dirname, '../../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html');

// The page calculates floating-point numbers with JavaScript, which has only double
// precision. Most results are right, but rounding twice or losing a tiny rest gives a
// wrong last bit or a wrong flag now and then. The page says so itself. The hardware
// must be exact, so here fpu_ref.js gives the results, and we count the differences.
const exact = require('../ex/fpu_ref.js').fpu;
const fp    = {results: 0, different: 0};

function takeModel(names) {
  const html  = fs.readFileSync(PAGE, 'utf8');
  const start = html.indexOf('<script>') + '<script>'.length;
  const stop  = html.indexOf('/* ===================== what the page knows', start);
  if (stop < 0) throw new Error('cannot find the end of the model in the page');

  const sandbox = vm.createContext({});
  vm.runInContext(html.slice(start, stop) + `\nglobalThis.model = {${names}};`, sandbox);

  const page = sandbox.fpu;
  sandbox.fpu = (op, rm, a, b, c) => {
    const want = exact(op, rm, a >>> 0, b >>> 0, c >>> 0), got = page(op, rm, a, b, c);
    fp.results++;
    if (want.v !== got.v >>> 0 || want.fl !== got.fl) fp.different++;
    return want;
  };
  return sandbox.model;
}

const CORE = takeModel('Sim, SCEN, loadScenario, assembleProgram, MAP, FP_OPS');

// =============================================================================
// 2. One clock cycle: which signals, in which order
// =============================================================================
// "now" is what the model did in this cycle. The names are those in the RTL.
// tb_core_golden.sv has the same list and checks that the names match.

const CACHE_STATE = ['IDLE', 'LOOKUP', 'REFILL_REQ', 'REFILL', 'RESPOND'];
const LSU_STATE   = ['IDLE', 'REQ1', 'REQ2', 'AMO_WR'];
const CTRL_STATE  = ['RUN', 'REDIRECT', 'IRQ_DRAIN', 'SLEEP'];

const when  = (condition, value) => condition ? value : null;     // null = do not care
const lanes = (be, value) => [3, 2, 1, 0].map(i => (be >> i) & 1 ? ((value >>> (8 * i)) & 255).toString(16).padStart(2, '0') : 'xx').join('');

const SIGNALS = [
  // IF
  ['if_pc',             now => now.if_pc],
  ['next_word',         now => now.fetch_addr],
  ['fetch_addr',        now => now.fa],
  ['fifo_count',        now => now.fifo.length],
  ['open',              now => now.outstanding],
  ['stopped',           now => now.fault_stop],
  ['waits_for_table',   now => now.vec_wait],
  ['handler_valid',     now => now.int_redirect],
  ['itcm_req',          now => now.itcm_req],
  ['cache_req',         now => now.ic_req],
  ['accepted',          now => now.req_accept],
  ['new_fault',         now => now.fault_new],
  ['cache_state',       now => CACHE_STATE.indexOf(now.ic_state)],
  ['instr_valid',       now => now.al.valid],
  ['if_idle',           now => now.if_idle],

  // IF/ID
  ['if_id.valid',         now => now.IFID.valid],
  ['if_id.pc',            now => when(now.IFID.valid, now.IFID.pc)],
  ['if_id.instr',         now => when(now.IFID.valid, now.IFID.instr)],
  ['if_id.instr_orig',    now => when(now.IFID.valid, now.IFID.raw)],
  ['if_id.is_compressed', now => when(now.IFID.valid, now.IFID.comp)],
  ['if_id.illegal_c',     now => when(now.IFID.valid, now.IFID.illegal_c)],
  ['if_id.fetch_fault',   now => when(now.IFID.valid, now.IFID.fault)],
  ['if_id.fault_addr',    now => when(now.IFID.valid && now.IFID.fault, now.IFID.fault_addr)],
  ['if_id.fault_cause',   now => when(now.IFID.valid && now.IFID.fault, now.IFID.fault_cause)],
  ['if_id.fault_vec',     now => when(now.IFID.valid && now.IFID.fault, now.IFID.vec)],

  // ID, and ID/EX. The other fields of the record have their own test in tb/id.
  ['id_stall',          now => now.id_stall],
  ['id_flush',          now => now.id_flush],
  ['id_halt',           now => now.halt],
  ['id_ex.valid',       now => now.IDEX.valid],
  ['id_ex.pc',          now => when(now.IDEX.valid, now.IDEX.pc)],
  ['id_ex.rs1_data',    now => when(now.IDEX.valid, now.IDEX.rs1_data)],
  ['id_ex.rs2_data',    now => when(now.IDEX.valid, now.IDEX.rs2_data)],
  ['id_ex.rs3_data',    now => when(now.IDEX.valid, now.IDEX.rs3_data)],
  ['id_ex.imm',         now => when(now.IDEX.valid, now.IDEX.imm)],
  ['id_ex.exc.valid',   now => when(now.IDEX.valid, now.IDEX.exc_valid)],

  // EX
  ['ex_busy',           now => now.ex_busy],
  ['ex_result',         now => when(now.IDEX.valid && !now.IDEX.exc_valid && !now.ex_busy && (now.IDEX.reg_write || now.memop), now.ex_result)],
  ['ex_redirect_valid', now => now.ex_redirect_valid],
  ['ex_redirect_pc',    now => when(now.ex_redirect_valid, now.target)],
  ['ex_fence_i',        now => now.ex_fence_i],
  ['ex_pmp_write',      now => now.ex_pmp_csr_wr],
  ['csr_req.we',        now => now.csrW !== null],
  ['csr_req.addr',      now => when(now.csrW, now.csrW && now.csrW.a)],
  ['csr_new_value',     now => when(now.csrW, now.csrW && now.csrW.v)],
  ['fflags_we',         now => now.fflags_we],
  ['fflags',            now => when(now.fflags_we, now.fflags)],
  ['ex_stall',          now => now.ex_stall],
  ['ex_kill',           now => now.ex_kill],
  ['ex_flush',          now => now.ex_flush],

  // Load/store unit
  ['lsu_exc.valid',     now => !!(now.L && now.L.fault)],
  ['lsu_exc.cause',     now => when(now.L && now.L.fault, now.L && now.L.fault && now.L.fault.cause)],
  ['lsu_exc.tval',      now => when(now.L && now.L.fault, now.L && now.L.fault && now.L.fault.tval)],
  ['lsu_state',         now => LSU_STATE.indexOf(now.fsm)],
  ['lsu_req_stall',     now => now.lsu_req_stall],
  ['lsu_resp_stall',    now => now.lsu_resp_stall],
  ['data_req.req',      now => now.data_req],
  ['data_req.addr',     now => when(now.data_req, now.part && now.part.addr)],
  ['data_req.we',       now => when(now.data_req, now.part && now.part.we)],
  ['data_req.be',       now => when(now.data_req, now.part && now.part.be)],
  ['data_req.wdata',    now => when(now.data_req && now.part.we, now.part && lanes(now.part.be, now.part.wdata))],
  ['data_req.lock',     now => when(now.data_req, now.part && now.part.lock)],
  ['data_rsp.gnt',      now => when(now.data_req, now.data_gnt)],
  ['data_rsp.rvalid',   now => now.data_rvalid],
  ['data_rsp.err',      now => when(now.data_rvalid, now.data_err)],
  ['data_rsp.rdata',    now => when(now.data_rvalid && !now.data_err && !now.dp.we, now.data_rdata)],
  ['reserved',          now => now.resv !== null],
  ['reserved_word',     now => when(now.resv !== null, now.resv >>> 2)],

  // EX/MEM
  ['ex_mem.valid',      now => now.EXMEM.valid],
  ['ex_mem.pc',         now => when(now.EXMEM.valid, now.EXMEM.pc)],
  ['ex_mem.result',     now => when(now.EXMEM.valid && !now.EXMEM.exc_valid && (now.EXMEM.reg_write || now.EXMEM.memop), now.EXMEM.alu_result)],
  ['ex_mem.reg_write',  now => !!(now.EXMEM.valid && now.EXMEM.reg_write)],
  ['ex_mem.rd',         now => when(now.EXMEM.valid && now.EXMEM.reg_write, now.EXMEM.rd)],
  ['ex_mem.exc.valid',  now => !!(now.EXMEM.valid && now.EXMEM.exc_valid)],
  ['ex_mem.exc.cause',  now => when(now.EXMEM.valid && now.EXMEM.exc_valid, now.EXMEM.exc_cause)],
  ['ex_mem.exc.tval',   now => when(now.EXMEM.valid && now.EXMEM.exc_valid, now.EXMEM.exc_tval)],
  ['mem_exc_valid',     now => now.mem_exc_valid],
  ['mem_reg_write',     now => now.mem_fwd_valid],
  // A load that was blocked because an older instruction traps has no data. It is thrown
  // away in this cycle, so its value is never used.
  ['mem_result',        now => when(now.mem_fwd_valid && !now.lsu_resp_stall && !now.EXMEM.killedNoReq, now.mem_result)],

  // MEM/WB
  ['mem_wb.valid',      now => now.MEMWB.valid],
  ['mem_wb.pc',         now => when(now.MEMWB.valid, now.MEMWB.pc)],
  ['mem_wb.exc.valid',  now => !!(now.MEMWB.valid && now.MEMWB.exc_valid)],
  ['mem_wb.exc.cause',  now => when(now.MEMWB.valid && now.MEMWB.exc_valid, now.MEMWB.exc_cause)],
  ['mem_wb.exc.tval',   now => when(now.MEMWB.valid && now.MEMWB.exc_valid, now.MEMWB.exc_tval)],
  ['rf_we',             now => now.wb_we],
  ['rf_rd',             now => when(now.wb_we, now.MEMWB.rd)],
  ['rf_data',           now => when(now.wb_we, now.wb_data)],
  ['trap_valid',        now => now.wb_trap_valid],
  ['mret_valid',        now => now.wb_mret_valid],
  ['wfi_valid',         now => now.wb_wfi_valid],

  // Interrupts
  ['irq.valid',         now => now.best !== null],
  ['irq.id',            now => when(now.best, now.best && now.best.id)],
  ['irq.level',         now => when(now.best, now.best && now.best.level)],
  ['irq_pending',       now => now.irq_pending],
  ['irq_wake',          now => now.irq_wake],
  ['irq_accept',        now => now.irq_accept],
  ['irq_commit',        now => now.irq_commit],

  // Controller
  ['ctrl_state',        now => CTRL_STATE.indexOf(now.state)],
  ['saved_pc',          now => when(now.state === 'IRQ_DRAIN' || now.state === 'SLEEP' || (now.state === 'REDIRECT' && now.use_saved), now.saved_pc)],
  ['if_stall',          now => now.if_stall],
  ['id_ex_hold',        now => now.id_ex_hold],
  ['id_ex_bubble',      now => now.id_ex_bubble],
  ['ex_mem_hold',       now => now.ex_mem_hold],
  ['ex_mem_bubble',     now => now.ex_mem_bubble],
  ['mem_wb_bubble',     now => now.mem_wb_bubble],
  ['redirect_valid',    now => now.redirect_valid],
  ['redirect_pc',       now => when(now.redirect_valid, now.redirect_pc)],
  ['redirect_vec',      now => when(now.redirect_valid, now.redirect_vec)],
  ['fetch_enable',      now => now.fetch_enable],
  ['core_sleep',        now => now.core_sleep],

  // Counters
  ['mcycle',            now => BigInt(now.csr.mcycle).toString(16)],
  ['minstret',          now => BigInt(now.csr.minstret).toString(16)],
  ['mtime',             now => now.mtime]];

// These change rarely, so they have their own line.
const CSRS = [
  ['priv_mode',      now => now.priv],
  ['mstatus',        now => now.csr.mstatus],
  ['mtvec',          now => now.csr.mtvec],
  ['mtvt',           now => now.csr.mtvt],
  ['mscratch',       now => now.csr.mscratch],
  ['mepc',           now => now.csr.mepc],
  ['mcause',         now => now.csr.mcause],
  ['mtval',          now => now.csr.mtval],
  ['mintthresh',     now => now.csr.mintthresh],
  ['active_level',   now => now.csr.mil],
  ['mcounteren',     now => now.csr.mcounteren],
  ['mcountinhibit',  now => now.csr.mcountinhibit],
  ['frm',            now => now.csr.frm],
  ['fflags',         now => now.csr.fflags],
  ['pmpcfg0',        now => now.csr.pmpcfg0],
  ['pmpcfg1',        now => now.csr.pmpcfg1],
  ...[0, 1, 2, 3, 4, 5, 6, 7].map(i => ['pmpaddr' + i, now => now.csr.pmpaddr[i]])];

// =============================================================================
// 3. Run a program and write the file
// =============================================================================

const lines  = [];
let   cycles = 0;
let   used   = new Map();              // memory that the program before has used

function hex(value) {
  if (value === null || value === undefined) return 'x';
  if (typeof value === 'string') return value;                    // already hexadecimal
  return (Number(value) >>> 0).toString(16);
}

const text = record => record.valid ? record.dis : '-';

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

// Git on Windows ends the lines of a file with \r\n. The assembler only knows \n.
const readProgram = file => fs.readFileSync(file, 'utf8').replace(/\r/g, '');

// Reads a program that is written in the assembler of the page. Two kinds of comment lines
// make something happen in the cycle that the page calls 90:
//
//   # irq 16 at 90                         interrupt line 16 goes up
//   # flip 2 bits of 0x10001000 at 90      a word in the ITCM or DTCM gets wrong bits
function readSource(title, source, cfg = {}, moreEvents = []) {
  const program = CORE.assembleProgram(source);
  if (program.errors.length > 0) {
    const {line, msg} = program.errors[0];
    throw new Error(`${title}, line ${line + 1}: ${msg}`);
  }
  const irqs  = [...source.matchAll(/^# irq (\d+) at (\d+)/gm)]
    .map(([, id, cycle]) => ({t: 'irq', id: +id, c: cycle - 1}));
  const flips = [...source.matchAll(/^# flip ([12]) bits? of (0x[0-9a-fA-F]+) at (\d+)/gm)]
    .map(([, bits, address, cycle]) => ({t: 'ecc', n: +bits, a: +address, c: cycle - 1}));
  return new CORE.Sim(program, cfg, [...irqs, ...flips, ...moreEvents]);
}

// =============================================================================
// 4. Run everything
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
