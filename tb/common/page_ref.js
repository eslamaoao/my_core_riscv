// -----------------------------------------------------------------------------
// File   : page_ref.js
// Owner  : Eslam Ashraf
// Brief  : Writes down what single functions of the HTML core explorer give, as tests
//          for single blocks of the RTL
// -----------------------------------------------------------------------------
//   node tb/common/page_ref.js rvc build/unit/rvc.txt         all 65,536 16-bit codes
//   node tb/common/page_ref.js pmp build/unit/pmp.txt 60000   random protection rules
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const vm   = require('vm');

const PAGE  = path.join(__dirname, '../../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html');
const html  = fs.readFileSync(PAGE, 'utf8');
const start = html.indexOf('<script>') + '<script>'.length;
const stop  = html.indexOf('/* ===================== what the page knows', start);
const model = vm.createContext({});
vm.runInContext(html.slice(start, stop) + '\nglobalThis.page = {expandC, pmpCheck};', model);

const [, , what, file, count = '1000'] = process.argv;
const hex   = value => (value >>> 0).toString(16).padStart(8, '0');
const lines = [];

// 16-bit instruction, 32-bit instruction, illegal
if (what === 'rvc') {
  for (let c = 0; c < 65536; c++) {
    if ((c & 3) === 3) continue;                                  // 32-bit instructions
    const {w, ill} = model.page.expandC(c);
    lines.push(`${hex(c)} ${hex(w)} ${ill ? 1 : 0}`);
  }
}

// address, mode, read, write, execute, pmpcfg0, pmpcfg1, pmpaddr0 to 7, allowed
if (what === 'pmp') {
  let   state  = 12345;
  const random = n => { state = (Math.imul(state, 1103515245) + 12345) >>> 0; return (state >>> 8) % n; };
  const word   = () => ((random(65536) << 16) | random(65536)) >>> 0;

  for (let n = 0; n < +count; n++) {
    // Regions close together, so that several of them match
    const base = random(3) ? 0x08000000 : word() >>> 2;
    const near = () => (base + random(64)) >>> 0;
    const pmpaddr = Array.from({length: 8}, () => random(4) ? near() : (near() | ((1 << random(12)) - 1)) >>> 0);
    pmpaddr.sort(() => random(3) - 1);
    const csr  = {pmpaddr, pmpcfg0: word() & 0x9F9F9F9F, pmpcfg1: word() & 0x9F9F9F9F};
    const addr = ((base + random(70)) * 4) >>> 0;
    const priv = random(2) ? 3 : 0;
    const need = random(4);                                       // read, write, execute, or read and write
    const kinds = [['R'], ['W'], ['X'], ['R', 'W']][need];
    const ok    = kinds.every(kind => model.page.pmpCheck(csr, priv, addr, kind).ok);
    const right = letter => kinds.includes(letter) ? 1 : 0;
    lines.push([hex(addr), priv, right('R'), right('W'), right('X'), hex(csr.pmpcfg0), hex(csr.pmpcfg1), ...pmpaddr.map(hex), ok ? 1 : 0].join(' '));
  }
}

fs.mkdirSync(path.dirname(file), {recursive: true});
fs.writeFileSync(file, lines.join('\n') + '\n');
console.log(`page_ref.js: ${lines.length} tests for ${what}`);
