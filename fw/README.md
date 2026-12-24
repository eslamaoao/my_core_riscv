# Software

| Folder | What is in it |
|---|---|
| [`boot`](boot) | The boot ROM: copies the program from flash to the ITCM and starts it |
| [`examples`](examples) | Small programs to try |
| [`asm.js`](asm.js) | Turns a program into a memory file |

The programs are written in the assembler of the core explorer. It knows all instructions of the core, labels, `li`, `la`,
`call`, `.word`, `.org` and 16-bit instructions.

Run a program on the RTL and compare it with the page, cycle by cycle:

```powershell
node tb/run.js fw/examples/hello.s
```

Build the boot ROM again after a change:

```powershell
node fw/asm.js fw/boot/boot.s fw/boot/boot_rom.hex ROM
```

A C compiler works too: the core is a normal RV32IMAC core with Zfinx. This folder does not have a linker script and start
code for it yet.
