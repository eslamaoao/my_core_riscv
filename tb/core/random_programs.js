// -----------------------------------------------------------------------------
// File   : random_programs.js
// Owner  : Eslam Ashraf
// Brief  : Random programs for the whole core, in the assembler of the core explorer
// -----------------------------------------------------------------------------
// A program is a list of small random pieces. Many of them do something that is hard
// for the pipeline: a load whose result is used at once, a store over two words, a jump
// to a place without memory, an atomic on the wrong memory, a CSR write right behind a
// load that fails. Interrupts come at random times on top of that.
//
// The registers have fixed jobs, so that a program always goes on:
//
//   x1 to x7     random values, used by most pieces (few, to get many dependencies)
//   x8, x9       data in the DTCM and in the SRAM on the bus
//   x10          an address without memory
//   x11, x12     random values, for 16-bit instructions
//   x13 to x15   trap handler and interrupt 16
//   x16 to x23   floating-point numbers
//   x24, x25     interrupts 17 and 7 (timer)
//   x26 to x28   addresses of devices, of data in the ITCM and in the flash
//   x29, x30     loop counter, jump target
//   x31          where to go on after a jump into nothing
// -----------------------------------------------------------------------------

let state = 1;
const next   = () => { state ^= state << 13; state ^= state >>> 17; state ^= state << 5; return state >>> 0; };
const random = n => next() % n;
const chance = percent => random(100) < percent;
const pick   = list => list[random(list.length)];

const r    = () => 'x' + random(8);
const w    = () => pick(['x11', 'x12', 'x12']);
const f    = () => 'x' + (16 + random(8));
const mode = () => pick(['rne', 'rne', 'rtz', 'rdn', 'rup', 'rmm', 'dyn']);

// Address registers: mostly the DTCM
const base = () => pick(['x8', 'x8', 'x8', 'x8', 'x9', 'x9', 'x27', 'x28']);

let labels = 0;                        // for loops inside a piece
const fresh = () => 'M' + labels++;

// [weight, piece]. A piece gets its own number, to jump to a later one.
const PIECES = [
  [30, () => `${pick(['add', 'sub', 'sll', 'slt', 'sltu', 'xor', 'srl', 'sra', 'or', 'and'])} ${r()}, ${r()}, ${r()}`],
  [14, () => `${pick(['addi', 'slti', 'sltiu', 'xori', 'ori', 'andi'])} ${r()}, ${r()}, ${random(4096) - 2048}`],
  [ 4, () => `${pick(['slli', 'srli', 'srai'])} ${r()}, ${r()}, ${random(32)}`],
  [ 5, () => `${pick(['lui', 'auipc'])} ${r()}, ${random(0x100000)}`],
  [ 3, () => `li ${r()}, ${pick([0, 1, -1, 0x7FFFFFFF, -0x80000000, 0x55555555, next() | 0])}`],

  // Memory, at every offset
  [26, () => `${pick(['lb', 'lh', 'lw', 'lw', 'lw', 'lbu', 'lhu'])} ${r()}, ${random(64)}(${base()})`],
  [18, () => `${pick(['sb', 'sh', 'sw', 'sw'])} ${r()}, ${random(64)}(${base()})`],
  [ 4, () => { const a = `${4 * random(16)}(${pick(['x8', 'x9'])})`; return `sw ${r()}, ${a}\n  lw ${r()}, ${a}`; }],
  [ 3, () => `lw x${1 + random(3)}, ${4 * random(16)}(${base()})\n  add ${r()}, x${1 + random(3)}, x${1 + random(3)}`],
  [ 2, () => `${pick(['lw', 'sw', 'lh', 'sb'])} ${r()}, ${random(8)}(x10)`],
  [ 2, () => `${pick(['lw', 'sw', 'lh', 'sh', 'lb'])} ${r()}, ${pick([0x10, 0x10, 0x14, 0x11, 0x12, 0x100, 0x104])}(x26)`],
  [ 1, () => `${pick(['lw', 'sw'])} ${r()}, ${pick(['0x700', '0x7F0'])}(x25)`],
  [ 1, () => `${pick(['lw', 'sw'])} ${r()}, 0(x24)`],
  [ 2, () => `${pick(['lw', 'sw', 'lh', 'sh', 'lhu'])} ${r()}, ${-1 - random(8)}(${pick(['x8', 'x8', 'x9'])})`],
  [ 1, () => { const l = fresh(); return `la x30, DTCM + 0xFFFE\n  ${pick(['lw', 'sw', 'lh', 'lhu'])} ${r()}, ${random(3)}(x30)`; }],

  // Atomics, also on the wrong memory and misaligned
  [ 7, () => `${pick(['amoswap', 'amoadd', 'amoxor', 'amoand', 'amoor', 'amomin', 'amomax', 'amominu', 'amomaxu'])}.w ${r()}, ${r()}, (${pick(['x8', 'x8', 'x9', 'x9', 'x27', 'x26', 'x10'])})`],
  [ 5, () => { const b = pick(['x8', 'x9']); return `lr.w ${r()}, (${b})\n  ${pick(['', '', 'addi x4, x4, 1\n  ', 'add x5, x4, x3\n  addi x4, x5, 7\n  '])}sc.w ${r()}, ${r()}, (${pick([b, b, 'x8'])})`; }],
  [ 2, () => `addi x30, x8, ${random(4)}\n  ${pick(['lr.w x1, (x30)', 'sc.w x2, x3, (x30)', 'amoadd.w x4, x5, (x30)'])}`],

  // Multiply and divide
  [ 8, () => `${pick(['mul', 'mulh', 'mulhsu', 'mulhu'])} ${r()}, ${r()}, ${r()}`],
  [ 3, () => `${pick(['div', 'divu', 'rem', 'remu'])} ${r()}, ${r()}, ${r()}`],

  // Floating point
  [ 4, () => `andi x1, ${r()}, ${pick([15, 255, 1023])}\n  fcvt.s.w ${f()}, x1, rne`],
  [ 6, () => `${pick(['fadd.s', 'fsub.s', 'fmul.s', 'fdiv.s'])} ${f()}, ${f()}, ${f()}, ${mode()}`],
  [ 4, () => `${pick(['fmadd.s', 'fmsub.s', 'fnmsub.s', 'fnmadd.s'])} ${f()}, ${f()}, ${f()}, ${f()}, ${mode()}`],
  [ 4, () => `${pick(['fsgnj.s', 'fsgnjn.s', 'fsgnjx.s', 'fmin.s', 'fmax.s', 'feq.s', 'flt.s', 'fle.s'])} ${pick([r(), f()])}, ${f()}, ${f()}`],
  [ 4, () => `${pick(['fsqrt.s', 'fcvt.w.s', 'fcvt.wu.s', 'fcvt.s.w', 'fcvt.s.wu'])} ${pick([r(), f()])}, ${pick([r(), f()])}, ${mode()}`],
  [ 1, () => `fclass.s ${r()}, ${pick([r(), f()])}`],

  // CSRs
  [ 6, () => `${pick(['csrrw', 'csrrs', 'csrrc'])} ${r()}, ${pick(['mscratch', 'mscratch', 'fflags', 'frm', 'fcsr', 'mtval', 'mepc', 'mcause', 'mtvt', 'mcounteren', 'mhartid', 'misa'])}, ${pick(['x0', r()])}`],
  [ 5, () => `${pick(['csrrwi', 'csrrsi', 'csrrci'])} ${r()}, ${pick(['mscratch', 'frm', 'fcsr', 'mcounteren', 'mcountinhibit', 'mintthresh'])}, ${random(32)}`],
  [ 4, () => `csrr ${r()}, ${pick(['mstatus', 'mepc', 'mcause', 'mtvec', 'cycle', 'instret', 'mcycle', 'minstret', 'mintstatus', 'mnxti', 'cycleh', 'pmpcfg0', 'pmpaddr1', 'mie'])}`],
  [ 2, () => `${pick(['csrsi', 'csrsi', 'csrci'])} mstatus, 8`],
  [ 1, () => `li x30, ${pick([0x20000, 0x200000, 0x1800, 0x21800])}\n  ${pick(['csrs', 'csrc'])} mstatus, x30`],
  [ 1, () => `csrw ${pick(['mcycle', 'minstret'])}, ${r()}`],

  // Memory protection. Region 1 lies in the data, never over the code.
  [ 2, () => `li x30, ${pick(['0x08000017', '0x0800001F', '0x08000013', '0x0C000015', '0x08000014'])}\n  csrw pmpaddr1, x30\n  li x30, ${pick([0x18, 0x19, 0x1B, 0x99, 0x10, 0x11, 0x08, 0x00])} * 256 + 0`.replace(/li x30, (\d+) \* 256 \+ 0/, (_, n) => `li x30, ${n * 256}\n  csrrs x0, pmpcfg0, x30`)],

  // Jumps
  [14, n => `${pick(['beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu'])} ${r()}, ${r()}, L${n + 1 + random(4)}`],
  [ 4, n => `jal ${r()}, L${n + 1 + random(4)}`],
  [ 3, n => `la x30, L${n + 1 + random(4)}\n  jalr ${r()}, ${random(2)}(x30)`],
  [ 3, () => { const l = fresh(); return `li x29, ${2 + random(3)}\n${l}:\n  ${pick(['lw x1, 0(x8)', 'add x2, x2, x1', 'c.addi x12, 1', 'sw x2, 4(x9)'])}\n  addi x29, x29, -1\n  ${pick(['bnez x29,', 'bne x0, x29,', 'bgtz x29,'])} ${l}`; }],
  [ 1, () => `jalr x1, ${pick([0, 2])}(${pick(['x10', 'x8', 'x9', 'x26'])})`],
  [ 1, () => `la x30, ITCM + 0x1FFFE\n  jalr x1, 0(x30)`],                // half an instruction at the end
  [ 1, () => `la x30, FLASH + ${pick(['0x9010', '0x9014', '0x9018', '0x9410'])}\n  jalr x1, 0(x30)`],

  // 16-bit instructions
  [10, () => pick([`c.addi ${w()}, ${random(63) - 31}`, `c.li ${w()}, ${random(64) - 32}`, `c.mv ${w()}, ${r()}`.replace('x0', 'x1'), `c.add ${w()}, x${1 + random(7)}`,
    `c.slli ${w()}, ${1 + random(30)}`, `c.srli ${w()}, ${1 + random(30)}`, `c.srai ${w()}, ${1 + random(30)}`, `c.andi ${w()}, ${random(64) - 32}`,
    `c.sub x12, x11`, `c.xor x12, x11`, `c.or x11, x12`, `c.and x12, x11`, `c.lw x12, ${4 * random(16)}(x8)`, `c.sw x11, ${4 * random(16)}(x9)`, `c.lui x12, ${1 + random(31)}`, 'c.nop'])],
  [ 2, n => `${pick(['c.beqz', 'c.bnez'])} ${w()}, L${n + 1 + random(2)}`],
  [ 1, n => `${pick(['c.j', 'c.jal'])} L${n + 1 + random(3)}`],

  // System
  [ 3, () => pick(['fence', 'fence.i', 'ecall', 'ebreak', 'c.ebreak'])],
  [ 1, () => 'wfi'],
  [ 2, () => pick(['.word 0xFFFFFFFF', '.word 0x0000000B', 'csrr x1, 0x7C0', 'sret', '.half 0', '.half 0x9002', `.word ${next()}`, `.half ${random(65536)}`])],
  [ 1, () => { const l = fresh(); return `la x30, ${l}\n  li x29, ${pick([0x00108093, 0x00210113, 0x40310133, 0x00000013])}\n  sw x29, 0(x30)\n  ${pick(['fence.i', 'fence.i', 'nop'])}\n  .align 2\n${l}: addi x3, x3, 3`; }]];

const TOTAL = PIECES.reduce((sum, [weight]) => sum + weight, 0);

function piece(n) {
  let ticket = random(TOTAL);
  return PIECES.find(([weight]) => (ticket -= weight) < 0)[1](n);
}

const words = count => Array.from({length: count}, next).join(', ');

function program(length) {
  const place = pick(['ITCM', 'ITCM', 'ITCM', 'ITCM', 'FLASH', 'ROM']);
  const user  = chance(40);
  const irqs  = [];
  for (let c = 60 + random(80); c < 6000; c += 40 + random(300)) {
    irqs.push(`# irq ${pick([16, 16, 17, 18])} at ${c}`);
    if (chance(30)) irqs.push(`# irq 17 at ${c + 1 + random(6)}`);      // while the first is being entered
  }

  const body = [];
  for (let n = 0; n < length; n++) {
    // x31 is set behind the label. So a jump to this place always leads to a later one.
    const exit = n % 8 === 0 ? `la x31, L${n + 8}\n  ` : '';
    body.push(`L${n}: ${exit}${piece(n)}`);
  }

  return irqs.join('\n') + frame(body.join('\n'), length, place, user);
}

// Everything around the pieces: start values, trap handlers and data
function frame(body, length, place, user) {
  return `
.clic 16, 10, 1
.clic 17, 20, 1
.clic 18, 5, 0
.clic 7, 15, 1
.org ${place}${place === 'FLASH' ? '+0x400' : ''}
start:
  la    x8, DTCM + 64
  la    x9, SRAM + 64
  li    x10, 0x50000000
  li    x26, 0x40000000
  la    x27, ITCM + 0x1C000
  la    x28, FLASH + 0x8000
  li    x25, 0x40000700
  li    x24, 0x40000E00
  la    x11, table
  csrw  mtvt, ${chance(92) ? 'x11' : pick(['x10', 'x26'])}                     # sometimes there is no table
  la    x31, L0
${chance(60) ? '  csrwi mcountinhibit, 0' : ''}
${chance(40) ? `  li x12, 0x40002000\n  li x1, ${200 + random(1500)}\n  sw x1, 8(x12)` : ''}
  csrsi mstatus, 8
${user ? userMode() : ''}
${body}
${Array.from({length: 9}, (_, i) => `L${length + i}: nop`).join('\n')}
done: j done
${HANDLERS}
.org DTCM
  .word ${words(40)}
.org SRAM
  .word ${words(40)}
.org ITCM + 0x1C000
  .word ${words(20)}
.org ITCM + 0x1FFFE
  .half 0x0093
.org FLASH + 0x8000
  .word ${words(20)}
.org FLASH + 0x9010                  # FENCE.I while the cache fetches the next line
  fence.i
  addi  x4, x4, 1
  fence.i
  addi  x5, x5, 1
  nop
  jalr  x0, 0(x1)
.org FLASH + 0x9410
  addi  x6, x6, 1
  fence.i
  c.jr  x1
`;
}

// Region 7 opens everything, region 0 may close a part of the data. MRET goes to L0.
const userMode = () => `
  li    x12, -1
  csrw  pmpaddr7, x12
  li    x12, 0x1F000000
  csrw  pmpcfg1, x12
  li    x12, ${pick(['0x08000017', '0x0C000013', '0x08000016'])}
  csrw  pmpaddr0, x12
  li    x12, ${pick([0x18, 0x19, 0x1B, 0x00, 0x13])}
  csrw  pmpcfg0, x12
  csrwi mcounteren, ${random(8)}
  li    x12, ${pick([0, 0x200000])}
  csrw  mstatus, x12
  la    x12, L0
  csrw  mepc, x12
  mret`;

// An exception goes on after the instruction that caused it, which has 2 or 4 bytes. If
// the fetch failed there is no such instruction, so go on at the address in x31.
const HANDLERS = `
.align 6
trap_handler:
  csrr  x13, mcause
  bltz  x13, other_irq
  slli  x13, x13, 20
  srli  x13, x13, 20
  addi  x13, x13, -1
  beqz  x13, fetch_failed
  csrr  x13, mepc
  lhu   x14, 0(x13)
  addi  x13, x13, 2
  andi  x14, x14, 3
  addi  x14, x14, -3
  bnez  x14, go_on
  addi  x13, x13, 2
go_on:
  csrw  mepc, x13
  mret
fetch_failed:
  csrw  mepc, x31
  mret
other_irq:
  csrr  x14, mnxti
  mret
.align 6
table:
  .space 28
  .word timer
  .space 32
  .word irq_16, irq_17
irq_16:                              # may be interrupted by a more urgent one
  csrr  x13, mepc
  csrr  x14, mcause
  csrsi mstatus, 8
  lw    x15, 0(x8)
  addi  x15, x15, 1
  csrci mstatus, 8
  csrw  mepc, x13
  csrw  mcause, x14
  mret
irq_17:
  addi  x24, x24, 0
  mret
timer:
  sw    x0, 0x10(x26)
  li    x15, -1
  sw    x15, -0x6F8 + 0x2000(x25)
  mret
`.replace('sw    x15, -0x6F8 + 0x2000(x25)', 'li    x14, 0x40002000\n  sw    x15, 8(x14)');

function begin(seed) {
  state = (seed * 2654435761) >>> 0 || 1;
  for (let i = 0; i < 10; i++) next();
}

// Only the program. The UVM environment chooses itself when interrupts come.
exports.source = function (seed) {
  begin(seed);
  return program(60 + random(60)).replace(/^# irq.*\n/gm, '');
};

// The usual frame around pieces that somebody else has made, with the labels L0, L1, ...
exports.around = function (pieces, seed) {
  begin(seed);
  return frame(pieces, pieces.match(/^L\d+:/gm).length, pick(['ITCM', 'ITCM', 'ITCM', 'FLASH']), chance(40));
};

exports.run = function (CORE, seed, count, emit) {
  begin(seed);

  for (let n = 0; n < count; n++) {
    const source = program(60 + random(60));
    // 18 waiting cycles are too many for the bridge, so every access fails. Not 8 to 16:
    // then the second half of a store over two transfers fails when the first half is
    // already written, and the model does not follow that.
    const cfg    = chance(50) ? {} : {sramWait: pick([0, 1, 2, 3, 4, 7, 18]), flashDataWait: pick([0, 3, 12, 16, 20]), periphWait: 1 + random(3), flashWord: pick([1, 4, 20])};
    const events = [];

    // Bit errors in the data that the program uses. Each word gets only one event: two of
    // them could hit different bits, and the model counts events, not bits.
    if (chance(30)) {
      const data = pick([CORE.MAP.DTCM.base, CORE.MAP.ITCM.base + 0x1C000]) + 64;
      for (let k = 0; k < 6; k++) {
        events.push({t: 'ecc', c: 100 + random(2000), a: data + 4 * (2 * k + (k ? random(2) : 0)), n: pick([1, 1, 2])});
      }
    }

    // Bit errors in the code
    if (chance(20) && source.includes('.org ITCM\n')) {
      for (let k = 0; k < 4; k++) {
        events.push({t: 'ecc', c: 1 + random(400), a: CORE.MAP.ITCM.base + 0x80 + 4 * (20 * k + random(20)), n: pick([1, 1, 2])});
      }
    }
    emit(`random_${seed}_${n}.s`, source, cfg, events);
  }
  return `${count} random programs, seed ${seed}`;
};
