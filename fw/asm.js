// -----------------------------------------------------------------------------
// File   : asm.js
// Owner  : Eslam Ashraf
// Brief  : Turns a program into memory files, with the assembler of the core explorer
// -----------------------------------------------------------------------------
//   node fw/asm.js fw/boot/boot.s fw/boot/boot_rom.hex ROM
//   node fw/asm.js my.s build/fw/my_itcm.hex ITCM
//
// The last word says which memory to write: ROM, ITCM, DTCM, SRAM or FLASH. The file
// has one 32-bit word in hex per line, from the start of that memory, for $readmemh.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const path = require('path');
const vm   = require('vm');

const PAGE  = path.join(__dirname, '../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html');
const html  = fs.readFileSync(PAGE, 'utf8');
const start = html.indexOf('<script>') + '<script>'.length;
const stop  = html.indexOf('/* ===================== what the page knows', start);
const model = vm.createContext({});
vm.runInContext(html.slice(start, stop) + '\nglobalThis.page = {assembleProgram, MAP};', model);

const [, , source, target, memory = 'ITCM'] = process.argv;
if (!source || !target) {
  console.log('usage: node fw/asm.js <program.s> <file.hex> [ROM | ITCM | DTCM | SRAM | FLASH]');
  process.exit(1);
}

// Git on Windows ends the lines of a file with \r\n. The assembler only knows \n.
const readProgram = file => fs.readFileSync(file, 'utf8').replace(/\r/g, '');

const program = model.page.assembleProgram(readProgram(source));
if (program.errors.length > 0) {
  for (const {line, msg} of program.errors) console.log(`${source}, line ${line + 1}: ${msg}`);
  process.exit(1);
}

const {base, size} = model.page.MAP[memory];
const words = [];
for (const [address, word] of program.words) {
  if (address >= base && address < base + size) words[(address - base) / 4] = word;
}
if (words.length === 0) {
  console.log(`${source} has nothing in the ${memory}`);
  process.exit(1);
}

fs.mkdirSync(path.dirname(target), {recursive: true});
fs.writeFileSync(target, Array.from(words, word => ((word || 0) >>> 0).toString(16).padStart(8, '0')).join('\n') + '\n');
console.log(`${target}: ${words.length} words for the ${memory}`);
