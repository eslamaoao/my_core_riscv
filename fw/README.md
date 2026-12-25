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

## Programs in C

The [core explorer](../docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html) can compile C:

1. Open the page, choose **File, New C program**, write the program and press **Compile**.
2. Press Play to watch it on the model.
3. Choose **File, Export, Program for the RTL tests**. This saves the program as a `.s` file.
4. Run this file on the RTL. The test compares it with the page in every clock cycle:

```powershell
node tb/run.js C:\path\to\my-c-program-rtl.s
```

The compiler is gcc 14.3 at [godbolt.org](https://godbolt.org). So Compile needs a network, and it sends the text of the
program there. `rvrt.h` has `print`, `print_int`, the LEDs, the switches and the timer. There is no `printf`, no `malloc`
and no `double`.

You can also use a RISC-V compiler on your own PC: **File, Export, C kit** saves start code, a linker script and `rvrt.h`.
The example of the kit links without a message, but this way has not run on the RTL yet.
