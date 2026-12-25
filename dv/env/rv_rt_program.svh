// -----------------------------------------------------------------------------
// File   : rv_rt_program.svh
// Owner  : Eslam Ashraf
// Brief  : Random programs made by UVM, with as many dependencies as possible
// -----------------------------------------------------------------------------
// tb/core/random_programs.js makes programs with a bit of everything. The programs here have one
// goal: stress the pipeline. Three of four operands are the result of one of the last three
// instructions. So forwarding, load-use, divides and late memory answers meet all the time.
//
//   random_instruction   one instruction, and its text for the assembler of the page
//   random_program       a list of them
//
// random_programs.js puts the usual frame around it: start values, trap handlers and data. In
// that frame x8 points to the DTCM and x9 to the SRAM. x1 to x7 are free.
// -----------------------------------------------------------------------------

class random_instruction extends uvm_sequence_item;
  typedef enum
  {
    ALU, IMMEDIATE, LOAD, STORE, POINTER, MULTIPLY, DIVIDE, FLOAT, FUSED, BRANCH, CSR, ATOMIC, SHORT
  } kind_e;

  rand kind_e kind;
  rand int    rd;
  rand int    rs [3];
  rand bit    close [3];               // this operand is the result of one of the last three
  rand int    offset;                  // of a load or store, in bytes
  rand bit    on_the_bus;              // SRAM, not DTCM

  int         recent [$];              // registers that the last three instructions write

  constraint registers    {rd inside {[1:7]}; foreach (rs[k]) rs[k] inside {[1:7]};}
  constraint often_close  {foreach (close[k]) close[k] dist {1 := 3, 0 := 1};}
  constraint use_recent   {foreach (rs[k]) (close[k] && (recent.size() > 0)) -> rs[k] inside {recent};}
  constraint near         {offset inside {[0:63]};}
  constraint mix          {kind dist {ALU := 20, IMMEDIATE := 6, LOAD := 20, STORE := 12, POINTER := 6, MULTIPLY := 8,
                                      DIVIDE := 4, FLOAT := 8, FUSED := 6, BRANCH := 8, CSR := 4, ATOMIC := 5, SHORT := 5};}

  `uvm_object_utils_begin(random_instruction)
    `uvm_field_enum(kind_e, kind, UVM_ALL_ON)
    `uvm_field_int(rd, UVM_ALL_ON | UVM_DEC)
    `uvm_field_sarray_int(rs, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(offset, UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "random_instruction");
    super.new(name);
  endfunction

  // The same choice without a constraint solver
  function void throw_dice();
    int ticket = between(0, 111);

    kind = (ticket < 20) ? ALU      : (ticket < 26)  ? IMMEDIATE : (ticket < 46)  ? LOAD   : (ticket < 58) ? STORE :
           (ticket < 64) ? POINTER  : (ticket < 72)  ? MULTIPLY  : (ticket < 76)  ? DIVIDE : (ticket < 84) ? FLOAT :
           (ticket < 90) ? FUSED    : (ticket < 98)  ? BRANCH    : (ticket < 102) ? CSR    : (ticket < 107) ? ATOMIC : SHORT;
    rd   = between(1, 7);
    foreach (rs[k])
     begin
      close[k] = chance(75);
      rs[k]    = (close[k] && (recent.size() > 0)) ? recent[between(0, recent.size() - 1)] : between(1, 7);
     end
    offset     = between(0, 63);
    on_the_bus = chance(50);
  endfunction

  // "number" is the place in the program. A branch jumps to a place behind it.
  function string text(int number);
    string base  = on_the_bus ? "x9" : "x8";
    string mode  = one_of("rne, rtz, rdn, rup, rmm, dyn");

    // Most instructions look like "name rd, rs1, rs2".
    string three = $sformatf("x%0d, x%0d, x%0d", rd, rs[0], rs[1]);
    string load  = $sformatf("lw x%0d, %0d(x%0d)", rd, offset % 4, rd);

    case (kind)
     ALU       : return {one_of("add, sub, sll, slt, sltu, xor, srl, sra, or, and"), " ", three};
     MULTIPLY  : return {one_of("mul, mulh, mulhsu, mulhu"), " ", three};
     DIVIDE    : return {one_of("div, divu, rem, remu"), " ", three};
     FLOAT     : return {one_of("fadd.s, fsub.s, fmul.s, fdiv.s"), " ", three, ", ", mode};
     FUSED     : return {one_of("fmadd.s, fmsub.s, fnmsub.s, fnmadd.s"), " ", three, $sformatf(", x%0d, ", rs[2]), mode};
     IMMEDIATE : return $sformatf("%s x%0d, x%0d, %0d", one_of("addi, slti, sltiu, xori, ori, andi"), rd, rs[0], between(-2048, 2047));
     LOAD      : return $sformatf("%s x%0d, %0d(%s)", one_of("lb, lh, lw, lw, lbu, lhu"), rd, offset, base);
     STORE     : return $sformatf("%s x%0d, %0d(%s)", one_of("sb, sh, sw, sw"), rs[1], offset, base);
     POINTER   : return {$sformatf("andi x%0d, x%0d, 60\n  add x%0d, x%0d, %s\n  ", rd, rs[0], rd, rd, base), load};
     BRANCH    : return $sformatf("%s x%0d, x%0d, L%0d", one_of("beq, bne, blt, bge, bltu, bgeu"), rs[0], rs[1], number + between(1, 4));
     CSR       : return $sformatf("%s x%0d, %s, x%0d", one_of("csrrw, csrrs, csrrc"), rd, one_of("mscratch, fcsr, fflags, mcounteren"), rs[0]);
     ATOMIC    : return $sformatf("%s x%0d, x%0d, (%s)", one_of("amoadd.w, amoswap.w, amoxor.w, amomax.w, amominu.w"), rd, rs[1], base);
     default   : return $sformatf("%s x%0d, x%0d", one_of("c.add, c.mv"), rd, rs[1]);
    endcase
  endfunction

  function bit writes_rd();
    writes_rd = !(kind inside {STORE, BRANCH});
  endfunction
endclass

// =============================================================================
// A list of them
// =============================================================================

class random_program extends uvm_object;
  `uvm_object_utils(random_program)

  int length = 100;

  function new(string name = "random_program");
    super.new(name);
  endfunction

  function string text();
    random_instruction item = random_instruction::type_id::create("item");
    string             lines = "";

    for (int n = 0; n < length; n++)
     begin
      // x31 tells the trap handler where to go on, if the core can not fetch.
      string exit = (n % 8 == 0) ? $sformatf("la x31, L%0d\n  ", n + 8) : "";

      `RANDOMIZE(item)
      lines = {lines, $sformatf("L%0d: %s%s\n", n, exit, item.text(n))};

      if (item.writes_rd()) item.recent.push_back(item.rd);
      if (item.recent.size() > 3) void'(item.recent.pop_front());
     end
    return lines;
  endfunction
endclass
