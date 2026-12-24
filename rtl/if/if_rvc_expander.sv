// -----------------------------------------------------------------------------
// File   : if_rvc_expander.sv
// Owner  : Eslam Ashraf
// Brief  : Block B9: turns a 16-bit instruction into the 32-bit one it stands for
// Spec   : IF stage specification, section 13
// -----------------------------------------------------------------------------
// ID then only has to know 32-bit instructions. Example:
//
//   c.addi x1, 1   =   0x0085   -->   addi x1, x1, 1   =   0x0010_8093
//
// Many 16-bit instructions have only 3 bits for a register number. They can only use
// x8 to x15.
//
// Encodings that this core does not have (floating-point loads and stores, 64-bit
// instructions) and reserved ones give o_illegal.
// -----------------------------------------------------------------------------

module if_rvc_expander
(
  input  logic [31:0] i_instr,         // 16-bit instruction: in the lower half
  input  logic        i_is_compressed, // 0 = already 32 bits, pass it through

  output logic [31:0] o_instr,
  output logic        o_illegal
);

// Opcodes and register numbers of the 32-bit instructions
localparam logic [6:0] OP_LOAD   = 7'b0000011;
localparam logic [6:0] OP_IMM    = 7'b0010011;
localparam logic [6:0] OP_STORE  = 7'b0100011;
localparam logic [6:0] OP_REG    = 7'b0110011;
localparam logic [6:0] OP_LUI    = 7'b0110111;
localparam logic [6:0] OP_BRANCH = 7'b1100011;
localparam logic [6:0] OP_JALR   = 7'b1100111;
localparam logic [6:0] OP_JAL    = 7'b1101111;
localparam logic [4:0] X0        = 5'd0;
localparam logic [4:0] RA        = 5'd1;             // return address
localparam logic [4:0] SP        = 5'd2;             // stack pointer

localparam logic [31:0] EBREAK   = 32'h0010_0073;

// The 32-bit formats
function automatic logic [31:0] i_type
  (input logic [11:0] imm, input logic [4:0] rs1, input logic [2:0] f3,
   input logic [4:0] rd, input logic [6:0] op);
  i_type = {imm, rs1, f3, rd, op};
endfunction

function automatic logic [31:0] s_type
  (input logic [11:0] imm, input logic [4:0] rs2, input logic [4:0] rs1, input logic [2:0] f3);
  s_type = {imm[11:5], rs2, rs1, f3, imm[4:0], OP_STORE};
endfunction

function automatic logic [31:0] r_type
  (input logic [6:0] f7, input logic [4:0] rs2, input logic [4:0] rs1, input logic [2:0] f3,
   input logic [4:0] rd);
  r_type = {f7, rs2, rs1, f3, rd, OP_REG};
endfunction

function automatic logic [31:0] b_type
  (input logic [12:0] imm, input logic [4:0] rs1, input logic [2:0] f3);
  b_type = {imm[12], imm[10:5], X0, rs1, f3, imm[4:1], imm[11], OP_BRANCH};
endfunction

function automatic logic [31:0] j_type(input logic [20:0] imm, input logic [4:0] rd);
  j_type = {imm[20], imm[10:1], imm[11], imm[19:12], rd, OP_JAL};
endfunction

// -----------------------------------------------------------------------------
// Fields of the 16-bit instruction
// -----------------------------------------------------------------------------

logic [15:0] c;
logic [4:0]  rd;                       // also rs1
logic [4:0]  rs2;
logic [4:0]  rd_s;                     // short numbers: x8 to x15
logic [4:0]  rs2_s;

assign c     = i_instr[15:0];
assign rd    = c[11:7];
assign rs2   = c[6:2];
assign rd_s  = {2'b01, c[9:7]};
assign rs2_s = {2'b01, c[4:2]};

// Immediates. Their bits are in a different order in almost every instruction.
logic [11:0] imm_6;                    // c.addi, c.li, c.andi
logic [11:0] imm_word;                 // c.lw, c.sw
logic [11:0] imm_lwsp;
logic [11:0] imm_swsp;
logic [11:0] imm_4spn;
logic [11:0] imm_16sp;
logic [20:0] imm_jump;
logic [12:0] imm_branch;

assign imm_6      = {{7{c[12]}}, c[6:2]};
assign imm_word   = {5'd0, c[5], c[12:10], c[6], 2'b00};
assign imm_lwsp   = {4'd0, c[3:2], c[12], c[6:4], 2'b00};
assign imm_swsp   = {4'd0, c[8:7], c[12:9], 2'b00};
assign imm_4spn   = {2'd0, c[10:7], c[12:11], c[5], c[6], 2'b00};
assign imm_16sp   = {{3{c[12]}}, c[4:3], c[5], c[2], c[6], 4'b0000};
assign imm_jump   = {{10{c[12]}}, c[8], c[10:9], c[6], c[7], c[2], c[11], c[5:3], 1'b0};
assign imm_branch = {{5{c[12]}}, c[6:5], c[2], c[11:10], c[4:3], 1'b0};

// -----------------------------------------------------------------------------
// One line per instruction. "ok" says when the encoding is legal.
// -----------------------------------------------------------------------------

logic [31:0] expanded;
logic        ok;

always_comb
 begin
  expanded = 32'd0;
  ok       = 1'b0;

  unique case ({c[1:0], c[15:13]})

   // Quadrant 0
   5'b00_000 :                                                               // c.addi4spn
    begin
     expanded = i_type(imm_4spn, SP, 3'b000, rs2_s, OP_IMM);
     ok       = (imm_4spn != '0);
    end
   5'b00_010 :                                                               // c.lw
    begin
     expanded = i_type(imm_word, rd_s, 3'b010, rs2_s, OP_LOAD);
     ok       = 1'b1;
    end
   5'b00_110 :                                                               // c.sw
    begin
     expanded = s_type(imm_word, rs2_s, rd_s, 3'b010);
     ok       = 1'b1;
    end

   // Quadrant 1
   5'b01_000 :                                                               // c.addi, c.nop
    begin
     expanded = i_type(imm_6, rd, 3'b000, rd, OP_IMM);
     ok       = 1'b1;
    end
   5'b01_001 :                                                               // c.jal
    begin
     expanded = j_type(imm_jump, RA);
     ok       = 1'b1;
    end
   5'b01_010 :                                                               // c.li
    begin
     expanded = i_type(imm_6, X0, 3'b000, rd, OP_IMM);
     ok       = 1'b1;
    end
   5'b01_011 :                                                               // c.addi16sp, c.lui
    begin
     expanded = (rd == SP) ? i_type(imm_16sp, SP, 3'b000, SP, OP_IMM)
                           : {{8{imm_6[11]}}, imm_6, rd, OP_LUI};
     ok       = ({c[12], c[6:2]} != '0);
    end
   5'b01_100 :
    begin
     unique case (c[11:10])
      2'b00 :                                                                // c.srli
       begin
        expanded = i_type({7'b0000000, rs2}, rd_s, 3'b101, rd_s, OP_IMM);
        ok       = !c[12];
       end
      2'b01 :                                                                // c.srai
       begin
        expanded = i_type({7'b0100000, rs2}, rd_s, 3'b101, rd_s, OP_IMM);
        ok       = !c[12];
       end
      2'b10 :                                                                // c.andi
       begin
        expanded = i_type(imm_6, rd_s, 3'b111, rd_s, OP_IMM);
        ok       = 1'b1;
       end
      default :
       begin
        ok       = !c[12];

        unique case (c[6:5])
         2'b00   : expanded = r_type(7'b0100000, rs2_s, rd_s, 3'b000, rd_s); // c.sub
         2'b01   : expanded = r_type(7'b0000000, rs2_s, rd_s, 3'b100, rd_s); // c.xor
         2'b10   : expanded = r_type(7'b0000000, rs2_s, rd_s, 3'b110, rd_s); // c.or
         default : expanded = r_type(7'b0000000, rs2_s, rd_s, 3'b111, rd_s); // c.and
        endcase
       end
     endcase
    end
   5'b01_101 :                                                               // c.j
    begin
     expanded = j_type(imm_jump, X0);
     ok       = 1'b1;
    end
   5'b01_110 :                                                               // c.beqz
    begin
     expanded = b_type(imm_branch, rd_s, 3'b000);
     ok       = 1'b1;
    end
   5'b01_111 :                                                               // c.bnez
    begin
     expanded = b_type(imm_branch, rd_s, 3'b001);
     ok       = 1'b1;
    end

   // Quadrant 2
   5'b10_000 :                                                               // c.slli
    begin
     expanded = i_type({7'b0000000, rs2}, rd, 3'b001, rd, OP_IMM);
     ok       = !c[12];
    end
   5'b10_010 :                                                               // c.lwsp
    begin
     expanded = i_type(imm_lwsp, SP, 3'b010, rd, OP_LOAD);
     ok       = (rd != X0);
    end
   5'b10_100 :
    begin
     if (rs2 != X0)                                                          // c.mv, c.add
      begin
       expanded = r_type(7'b0000000, rs2, c[12] ? rd : X0, 3'b000, rd);
       ok       = 1'b1;
      end
     else if (rd != X0)                                                      // c.jr, c.jalr
      begin
       expanded = i_type(12'd0, rd, 3'b000, c[12] ? RA : X0, OP_JALR);
       ok       = 1'b1;
      end
     else                                                                    // c.ebreak
      begin
       expanded = EBREAK;
       ok       = c[12];
      end
    end
   5'b10_110 :                                                               // c.swsp
    begin
     expanded = s_type(imm_swsp, rs2, SP, 3'b010);
     ok       = 1'b1;
    end

   default : ;
  endcase
 end

always_comb
 begin
  if (!i_is_compressed)
   begin
    o_instr   = i_instr;
    o_illegal = 1'b0;
   end
  else
   begin
    o_instr   = ok ? expanded : 32'd0;
    o_illegal = !ok;
   end
 end

endmodule
