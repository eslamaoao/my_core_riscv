// -----------------------------------------------------------------------------
// File   : golden.js
// Owner  : Eslam Ashraf
// Brief  : Runs the HTML explorers and writes down what ID must do in every cycle
// -----------------------------------------------------------------------------
// The HTML explorers are the golden model of the ID stage:
//
//   core-explorer/rv-rt-core-explorer.html    runs complete programs
//   id-stage/id-stage-explorer.html           shows ID in one single situation
//
// This script takes the model out of the two pages and runs it without a browser.
// Nothing is copied into this file, so a change in a page also changes the test.
//
//   node tb/id/golden.js build/id/golden.txt              everything
//   node tb/id/golden.js build/id/golden.txt my.s         only your own program
//
// The output has one line per clock cycle: what goes into ID, and what must come
// out. tb_id_golden.sv gives the same inputs to the RTL and compares the outputs.
//
// Contents
//   1. Take the model out of the pages
//   2. Write one clock cycle
//   3. Programs          (core explorer)
//   4. Single situations (ID explorer)
//   5. Random situations and programs
//   6. Run everything
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const vm   = require('vm');

// =============================================================================
// 1. Take the model out of the pages
// =============================================================================
// The model is the first part of the script in the page. The part after it draws
// the page and needs a browser. "end" is the comment between the two parts.

const DOCS = path.join(__dirname, '../../docs/04-microarchitecture-design');

function takeModel(page, end, names) {
  const html  = fs.readFileSync(path.join(DOCS, page), 'utf8');
  const start = html.indexOf('<script>') + '<script>'.length;
  const stop  = html.indexOf(end, start);
  if (stop < 0) throw new Error(`${page}: cannot find the end of the model, "${end}"`);

  const sandbox = vm.createContext({});
  vm.runInContext(html.slice(start, stop) + `\nglobalThis.model = {${names}};`, sandbox);
  return sandbox.model;
}

const CORE = takeModel('core-explorer/rv-rt-core-explorer.html',
                       '/* ===================== what the page knows',
                       'Sim, SCEN, loadScenario, assembleProgram');

const ID   = takeModel('id-stage/id-stage-explorer.html',
                       '/* ===================== self test of the library',
                       'SC, BASE, ctxFrom, computeID, disasm, CSRS, ALU_OPS, SRC_A, SRC_B, WBSEL');

// =============================================================================
// 2. Write one clock cycle
// =============================================================================
// Both lists are in the order in which tb_id_golden.sv reads them.

const INPUTS = [
  'if_valid', 'if_pc', 'if_instr', 'if_instr_orig', 'if_is_compressed',
  'if_illegal_c', 'if_fetch_fault', 'if_fault_addr', 'if_fault_cause', 'if_fault_vec',
  'ex_result', 'ex_busy', 'mem_reg_write', 'mem_rd', 'mem_result', 'wb_we', 'wb_rd', 'wb_data',
  'flush', 'halt', 'id_ex_hold', 'id_ex_bubble',
  'priv_mode', 'frm', 'mstatus_tw', 'mcounteren'];

const RECORD = [
  'valid', 'pc', 'pc_link', 'rs1_data', 'rs2_data', 'rs3_data', 'imm', 'rd', 'funct3',
  'alu_op', 'alu_src_a', 'alu_src_b', 'branch', 'jal', 'jalr', 'md_en', 'md_op', 'fp_en', 'fp_op', 'fp_rm',
  'mem_read', 'mem_write', 'amo_en', 'amo_op', 'amo_aq', 'amo_rl',
  'csr_en', 'csr_op', 'csr_imm', 'csr_status', 'csr_addr', 'csr_we', 'csr_re', 'reg_write', 'wb_sel',
  'fence', 'fence_i', 'ecall', 'ebreak', 'mret', 'wfi', 'exc_valid', 'exc_cause', 'exc_tval', 'exc_vec'];

// The pages show these four as names. Their codes are in the pages too.
const CODE = {
  alu_op    : name => ID.ALU_OPS.indexOf(name),
  alu_src_a : name => ID.SRC_A[name],
  alu_src_b : name => ID.SRC_B[name],
  wb_sel    : name => ID.WBSEL[name]};

const lines = [];
let   cycles = 0;

// "x" has two meanings. As an input: there is no valid value now, so ID must not
// use it. As an output: the golden model does not care.
function hex(value) {
  if (value === null || value === undefined) return 'x';
  if (typeof value === 'string') return value;                    // already hexadecimal
  return (Number(value) >>> 0).toString(16);
}

// record = what the ID/EX register holds in this cycle, comment = for the reader
function writeCycle(cycle, inputs, idStall, record, comment) {
  const known = value => value !== null && value !== undefined;
  const out   = RECORD.map(name => {
    if (!record.valid) return name === 'valid' ? '0' : 'x';       // a bubble has no other values
    const value = record[name];
    return hex(known(value) && CODE[name] ? CODE[name](value) : value);
  });
  lines.push([cycle, ...INPUTS.map(name => hex(inputs[name])), hex(idStall), ...out, '#', comment].join(' '));
  cycles++;
}

// A new test. The testbench resets the RTL here. The registers have no reset, so
// they are written first, through the WB port, in the cycles -32 to -1.
function startTest(title, registers) {
  lines.push('TEST ' + title);
  for (let r = 0; r < 32; r++) {
    writeCycle(r - 32, {...IDLE, wb_we: 1, wb_rd: r, wb_data: registers[r]}, 0, {valid: 0}, `write x${r}`);
  }
}

// Nothing in ID, nothing to forward, machine mode
const IDLE = {
  if_valid: 0, ex_busy: 0, mem_reg_write: 0, wb_we: 0, flush: 0, halt: 0, id_ex_hold: 0, id_ex_bubble: 0,
  priv_mode: 3, frm: 0, mstatus_tw: 0, mcounteren: 0};

// =============================================================================
// 3. Programs (core explorer)
// =============================================================================
// The page simulates the complete core. In every cycle, the RTL gets what the ID
// stage of the page gets from IF, EX, MEM, WB, the CSR file and the controller.
//
// The page calls the first cycle "Cycle 1", but the model inside counts from 0.
// The output uses the numbers of the page.

function runProgram(title, sim, maxCycles) {
  startTest(title, sim.s.rf);

  for (let n = 0; n < maxCycles && !sim.s.ended; n++) {
    const now = sim.step();
    const [ifId, idEx, exMem, memWb] = [now.IFID, now.IDEX, now.EXMEM, now.MEMWB];

    const exHasResult = idEx.valid && !now.ex_busy && !idEx.mem_read && !idEx.amo_en;

    const inputs = {
      ...ifIdOf(ifId.valid, ifId.pc, ifId.instr, ifId.raw, ifId.comp, ifId.illegal_c,
                ifId.fault, ifId.fault_addr, ifId.fault_cause, ifId.vec),

      ex_result     : exHasResult ? now.ex_result : null,
      ex_busy       : now.ex_busy,
      mem_reg_write : now.mem_fwd_valid,
      mem_rd        : exMem.valid ? exMem.rd : null,
      mem_result    : exMem.valid && !now.lsu_resp_stall ? now.mem_result : null,
      wb_we         : now.wb_we,
      wb_rd         : memWb.valid ? memWb.rd : null,
      wb_data       : memWb.valid ? now.wb_data : null,

      flush         : now.id_flush,
      halt          : now.halt,
      id_ex_hold    : now.id_ex_hold,
      id_ex_bubble  : now.id_ex_bubble,

      priv_mode     : now.priv,
      frm           : now.csr.frm,
      mstatus_tw    : (now.csr.mstatus >>> 21) & 1,
      mcounteren    : now.csr.mcounteren & 7};

    writeCycle(now.c + 1, inputs, now.id_stall, idEx, `ID ${ifId.valid ? ifId.dis : '-'} | EX ${idEx.valid ? idEx.dis : '-'}`);
  }
}

// Runs a program that is written in the assembler of the page. A comment line like
// "# irq 16 at 90" raises interrupt line 16 in the cycle that the page calls 90.
function runSource(title, source, maxCycles) {
  const program = CORE.assembleProgram(source);
  if (program.errors.length > 0) {
    const {line, msg} = program.errors[0];
    throw new Error(`${title}, line ${line + 1}: ${msg}`);
  }
  const events = [...source.matchAll(/^# irq (\d+) at (\d+)/gm)].map(([, id, cycle]) => ({t: 'irq', id: +id, c: cycle - 1}));
  runProgram(title, new CORE.Sim(program, {}, events), maxCycles);
}

// The IF/ID register. In a bubble only "valid" has a value. For a 16-bit
// instruction, only the lower half of the original bits has a meaning.
function ifIdOf(valid, pc, instr, original, compressed, illegalC, fault, faultAddr, faultCause, vector) {
  if (!valid) return {if_valid: 0};
  return {
    if_valid         : 1,
    if_pc            : pc,
    if_instr         : instr,
    if_instr_orig    : compressed ? 'xxxx' + (original & 0xFFFF).toString(16).padStart(4, '0') : instr,
    if_is_compressed : compressed,
    if_illegal_c     : illegalC,
    if_fetch_fault   : fault,
    if_fault_addr    : faultAddr || 0,
    if_fault_cause   : faultCause || 0,
    if_fault_vec     : vector};
}

// =============================================================================
// 4. Single situations (ID explorer)
// =============================================================================
// The page shows ID in one cycle c: the instruction in ID, and which older
// instructions are in EX, MEM and WB. The RTL needs two cycles for the same:
//
//   cycle 1: an instruction that puts the right thing into EX goes through ID
//   cycle 2: the situation itself. Its result is in ID/EX in the next cycle 1.

let   idEx     = {valid: 0};           // what the ID/EX register holds
let   idExText = '-';                  // where that came from
let   restore  = null;                 // register to write back after a situation
let   clock    = 0;

function startSituations(title) {
  startTest(title, ID.BASE().rf);
  idEx     = {valid: 0};
  idExText = '-';
  restore  = null;
  clock    = 0;
}

// One cycle of the ID page. The hold and bubble equations are in the controller
// specification, section 4.2.
function situationCycle(c, text) {
  const id     = ID.computeID(c);
  const hold   = c.ex_busy && !c.flush;
  const bubble = c.flush || (!c.ex_busy && (id.id_stall || c.halt));

  const inputs = {
    ...ifIdOf(c.if_valid, c.pc, c.instr, c.orig, c.comp, c.illegal_c, c.fetch_fault, c.fault_addr, 0, c.fault_vec),
    ex_result     : c.ex_valid && !c.ex_is_load && !c.ex_busy ? c.ex_result : null,
    ex_busy       : c.ex_busy,
    mem_reg_write : c.mem_reg_write,
    mem_rd        : c.mem_rd,
    mem_result    : c.mem_result,
    wb_we         : c.wb_we,
    wb_rd         : c.wb_rd,
    wb_data       : c.wb_data,
    flush         : c.flush,
    halt          : c.halt,
    id_ex_hold    : hold,
    id_ex_bubble  : bubble,
    priv_mode     : c.priv_m ? 3 : 0,
    frm           : c.frm,
    mstatus_tw    : c.tw,
    mcounteren    : (c.ir << 2) | c.cy};

  writeCycle(clock++, inputs, id.id_stall, idEx, `ID ${text} | EX ${idExText}`);

  // The ID/EX register at the clock edge
  if (!hold) {
    idEx     = !bubble && id.valid ? id.o : {valid: 0};
    idExText = text;
  }
}

function runSituation(title, c) {
  // Cycle 1: a load or an ADDI that writes the right register, a store that has
  // the same number in its rd field but does not write it, or a bubble
  const before = ID.BASE();
  before.if_valid = c.ex_valid;
  before.instr    = (c.ex_rd << 7) | (!c.ex_reg_write ? 0x00002023 : c.ex_is_load ? 0x00002003 : 0x00000013);
  if (restore !== null) Object.assign(before, {wb_we: 1, wb_rd: restore, wb_data: before.rf[restore]});
  situationCycle(before, `${ID.disasm(before.instr)} (to prepare the next cycle)`);

  // Cycle 2: the situation
  situationCycle(c, `"${title}": ${ID.disasm(c.instr)}`);
  restore = c.wb_we ? c.wb_rd : null;
}

// =============================================================================
// 5. Random situations and programs
// =============================================================================
// Always the same random numbers, so a mismatch can be repeated.

let seed = 1;
function random(n) {                                              // 0 to n - 1
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
  return Math.floor(seed / 4294967296 * n);
}
const chance  = percent => random(100) < percent;
const pick    = list => list[random(list.length)];
const word    = () => ((random(65536) << 16) | random(65536)) >>> 0;

// An instruction word. The fields that decide which instruction it is come from
// short lists, so that most words are legal, or almost legal.
function randomInstruction() {
  const opcode = pick([0x37, 0x17, 0x6F, 0x67, 0x63, 0x03, 0x23, 0x13, 0x33, 0x33, 0x0F, 0x73, 0x73, 0x2F, 0x53, 0x53,
                       0x43, 0x47, 0x4B, 0x4F, 0x07, 0x27, 0x0B]);
  let   funct7 = pick([0x00, 0x00, 0x01, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x20, 0x2C, 0x50, 0x60, 0x68, 0x70, random(128)]);
  let   rs2    = pick([0, 1, random(8), random(32)]);
  let   funct3 = random(8);
  const rs1    = pick([0, random(8), random(32)]);
  const rd     = pick([0, random(8), random(32)]);

  if (opcode === 0x2F) { funct3 = pick([2, 2, 2, 3]); funct7 = random(32) << 2 | random(4); }
  if (opcode === 0x73 && funct3 === 0) return pick([0x00000073, 0x00100073, 0x30200073, 0x10500073, 0x10200073,
                                                    0x30200073 | rs1 << 15, (word() & 0xFFF00000 | 0x73) >>> 0]);
  if (opcode === 0x73) {
    const existing = Object.keys(ID.CSRS).map(Number);
    const counters = [0xC00, 0xC02, 0xC80, 0xC82];                // user mode can read these
    const csr      = pick([pick(existing), pick(existing), pick(counters), random(4096)]);
    funct7 = csr >>> 5;
    rs2    = csr & 31;
  }
  return ((funct7 << 25) | (rs2 << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode) >>> 0;
}

function randomSituation() {
  const c         = ID.BASE();
  c.instr         = randomInstruction();
  c.pc            = word() & ~1;
  c.if_valid      = chance(95) ? 1 : 0;
  c.comp          = chance(25) ? 1 : 0;
  c.orig          = random(65536);
  c.illegal_c     = c.comp && chance(10) ? 1 : 0;
  c.fetch_fault   = chance(4) ? 1 : 0;
  c.fault_addr    = word();
  c.fault_vec     = random(2);

  // The older instructions. Their rd is often a register that this one reads, but
  // not all of them write it.
  const nearby = () => pick([(c.instr >>> 15) & 31, (c.instr >>> 20) & 31, c.instr >>> 27, random(32)]);
  Object.assign(c, {ex_rd: nearby(), ex_result: word(), mem_rd: nearby(), mem_result: word(), wb_rd: nearby(), wb_data: word()});
  c.ex_valid      = chance(60) ? 1 : 0;
  c.ex_reg_write  = c.ex_valid && chance(85) ? 1 : 0;
  c.ex_is_load    = c.ex_reg_write && chance(35) ? 1 : 0;
  c.ex_busy       = c.ex_valid && !c.ex_is_load && chance(12) ? 1 : 0;
  c.mem_reg_write = chance(40) ? 1 : 0;
  c.wb_we         = chance(40) ? 1 : 0;

  c.flush         = chance(8)  ? 1 : 0;
  c.halt          = chance(8)  ? 1 : 0;
  c.priv_m        = chance(60) ? 1 : 0;
  c.tw            = random(2);
  c.cy            = random(2);
  c.ir            = random(2);
  c.frm           = random(8);
  return c;
}

// A program in the assembler of the core page. Paste it into the page to see it
// run ("Your turn"). It only jumps forward, so it always ends. x8 points to the
// DTCM, x9 to the SRAM on the slow bus and x10 to an address without memory.
function randomProgram(length) {
  const r     = () => 'x' + random(8);                            // few registers: many dependencies
  const label = n  => 'L' + (n + 1 + random(4));
  const kinds = [
    [30, () => `${pick(['add', 'sub', 'sll', 'slt', 'sltu', 'xor', 'srl', 'sra', 'or', 'and'])} ${r()}, ${r()}, ${r()}`],
    [15, () => `${pick(['addi', 'slti', 'sltiu', 'xori', 'ori', 'andi'])} ${r()}, ${r()}, ${random(4096) - 2048}`],
    [ 4, () => `${pick(['slli', 'srli', 'srai'])} ${r()}, ${r()}, ${random(32)}`],
    [ 4, () => `${pick(['lui', 'auipc'])} ${r()}, ${random(0x100000)}`],
    [22, () => `${pick(['lb', 'lh', 'lw', 'lw', 'lw', 'lbu', 'lhu'])} ${r()}, ${random(64)}(${pick(['x8', 'x8', 'x8', 'x9'])})`],
    [12, () => `${pick(['sb', 'sh', 'sw', 'sw'])} ${r()}, ${random(64)}(${pick(['x8', 'x8', 'x8', 'x9'])})`],
    [ 6, () => `${pick(['mul', 'mulh', 'mulhsu', 'mulhu'])} ${r()}, ${r()}, ${r()}`],
    [ 2, () => `${pick(['div', 'divu', 'rem', 'remu'])} ${r()}, ${r()}, ${r()}`],
    [ 8, () => `${pick(['fadd.s', 'fsub.s', 'fmul.s', 'fdiv.s'])} ${r()}, ${r()}, ${r()}, ${pick(['rne', 'rtz', 'dyn'])}`],
    [ 8, () => `${pick(['fmadd.s', 'fmsub.s', 'fnmsub.s', 'fnmadd.s'])} ${r()}, ${r()}, ${r()}, ${r()}`],
    [ 4, () => `${pick(['fsgnj.s', 'fsgnjx.s', 'fmin.s', 'fmax.s', 'feq.s', 'flt.s', 'fle.s'])} ${r()}, ${r()}, ${r()}`],
    [ 4, () => `${pick(['fsqrt.s', 'fcvt.w.s', 'fcvt.wu.s', 'fcvt.s.w', 'fcvt.s.wu', 'fclass.s'])} ${r()}, ${r()}`],
    [ 6, () => `${pick(['amoswap', 'amoadd', 'amoxor', 'amoand', 'amoor', 'amomin', 'amomaxu', 'sc'])}.w ${r()}, ${r()}, (x8)`],
    [ 2, () => `lr.w ${r()}, (x8)`],
    [ 6, () => `${pick(['csrrw', 'csrrs', 'csrrc'])} ${r()}, ${pick(['mscratch', 'mscratch', 'fflags', 'frm', 'mtval', 'cycle', 'mhartid'])}, ${r()}`],
    [ 5, () => `${pick(['csrrwi', 'csrrsi', 'csrrci'])} ${r()}, ${pick(['mscratch', 'frm', 'fcsr', 'mcounteren', 'instret'])}, ${random(8)}`],
    [12, n  => `${pick(['beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu'])} ${r()}, ${r()}, ${label(n)}`],
    [ 4, n  => `jal ${r()}, ${label(n)}`],
    [ 4, () => `c.mv ${pick(['x1', 'x2', 'x3'])}, ${pick(['x4', 'x5', 'x6'])}\n  c.addi ${pick(['x1', 'x2', 'x3'])}, ${random(60) - 30}`],
    [ 2, () => pick(['fence', 'fence.i', 'ecall', 'ebreak', 'wfi'])],
    [ 2, () => pick(['.word 0xFFFFFFFF', '.word 0x0000000B', 'csrr x1, 0x7C0', 'sret'])],
    [ 2, () => `lw ${r()}, 0(x10)`]];

  const total = kinds.reduce((sum, [weight]) => sum + weight, 0);
  function oneLine(n) {
    let ticket = random(total);
    return kinds.find(([weight]) => (ticket -= weight) < 0)[1](n);
  }

  const body = [];
  for (let n = 0; n < length; n++) body.push(`L${n}: ${oneLine(n)}`);
  const irqs  = [60 + random(100), 200 + random(200)].map(cycle => `# irq 16 at ${cycle}`);
  const start = chance(50) ? USER_MODE.replace('STATUS', random(2) * 0x200000).replace('COUNTERS', random(8)) : '';
  return `${irqs.join('\n')}
.clic 16, 10, 1                 # interrupt line 16, level 10, vectored
  la    x8, DTCM + 64
  la    x9, SRAM + 64
  li    x10, 0x50000000
  la    x11, table
  csrw  mtvt, x11
  csrsi mstatus, 8
${start}
${body.join('\n')}
${[0, 1, 2, 3].map(n => `L${length + n}: nop`).join('\n')}
done: j done
${HANDLERS}`;
}

// PMP region 0 opens everything, then MRET goes to user mode. STATUS sets mstatus.TW
// (bit 21) or not.
const USER_MODE = `
  li    x12, -1
  csrw  pmpaddr0, x12
  li    x12, 0x1F
  csrw  pmpcfg0, x12
  csrwi mcounteren, COUNTERS
  li    x12, STATUS
  csrw  mstatus, x12
  la    x12, L0
  csrw  mepc, x12
  mret`;

// A trap goes on after the instruction that caused it. x13 to x15 belong to the
// handlers, so an interrupt changes nothing that the program uses.
const HANDLERS = `
.align 6
trap_handler:
  csrr  x13, mepc
  addi  x13, x13, 4
  csrw  mepc, x13
  mret
.align 6
table:
  .space 64
  .word interrupt
interrupt:
  addi  x14, x14, 1
  lw    x15, 0(x8)
  mret`;

// =============================================================================
// 6. Run everything
// =============================================================================

const [, , file, ownProgram] = process.argv;
if (!file) throw new Error('usage: node golden.js <output file> [program.s]');

const RANDOM_SITUATIONS = 20000;
const RANDOM_PROGRAMS   = 40;

function everything() {
  // All programs of the core page. Some of them never end, so there is a limit.
  for (const scenario of CORE.SCEN) {
    runProgram(`core explorer, program "${scenario.t}"`, CORE.loadScenario(scenario), 1000);
  }

  // All corner cases of the ID page
  startSituations('ID explorer, corner cases');
  for (const corner of ID.SC) runSituation(corner.t, ID.ctxFrom(corner));

  startSituations('ID explorer, random situations');
  for (let n = 0; n < RANDOM_SITUATIONS; n++) runSituation(`random ${n}`, randomSituation());

  // Each random program is saved next to the output file, ready for the page
  for (let n = 0; n < RANDOM_PROGRAMS; n++) {
    const name   = `random_${n}.s`;
    const source = randomProgram(80);
    fs.writeFileSync(path.join(path.dirname(file), name), source);
    runSource(`core explorer, program ${name}`, source, 1500);
  }
  return `${CORE.SCEN.length} programs and ${ID.SC.length} corner cases of the pages, ` +
         `${RANDOM_PROGRAMS} random programs, ${RANDOM_SITUATIONS} random situations`;
}

function onlyOwnProgram() {
  runSource(`core explorer, program ${path.basename(ownProgram)}`, fs.readFileSync(ownProgram, 'utf8').replace(/\r/g, ''), 20000);
  return ownProgram;
}

lines.push('# cycle ' + INPUTS.join(' ') + ' id_stall ' + RECORD.join(' '));
const what = ownProgram ? onlyOwnProgram() : everything();
lines.push('END');
fs.writeFileSync(file, lines.join('\n') + '\n');
console.log(`golden.js: ${what}, ${cycles} clock cycles`);
