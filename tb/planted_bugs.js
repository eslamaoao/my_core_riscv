// -----------------------------------------------------------------------------
// File   : planted_bugs.js
// Owner  : Eslam Ashraf
// Brief  : Tests the tests: puts one bug at a time into a copy of the design and looks
//          whether a test finds it
// -----------------------------------------------------------------------------
//   node tb/run.js                      first: it makes the files that the tests need
//   node tb/planted_bugs.js             all bugs, about 25 minutes
//   node tb/planted_bugs.js 3 17        only these two
//
// Some of these changes are harmless. They remove a second safety net, and another part of
// the design still prevents the problem. The list says why. Every other bug must be found.
// If one is not, a test is missing.
//
// The files of the design are not changed. The copies are in build/bugs, and are deleted
// afterwards.
// -----------------------------------------------------------------------------

const fs   = require('fs');
const os   = require('os');
const path = require('path');
const {BENCHES, UNTIL_END, tool, must, run, forAll, passed} = require('./simulator.js');

const full = name => path.resolve(name).replace(/\\/g, '/');
const OUT  = full(`build/bugs/${process.pid}`);                    // a new folder for every run
const MADE = full('build/sim');

// -----------------------------------------------------------------------------
// The bugs:  file, text in the design, what it becomes, test of this block, why harmless
// -----------------------------------------------------------------------------

const BUGS = [
  // IF
  ['if/if_request_ctrl', "< 3'(FIFO_WORDS)", "<= 3'(FIFO_WORDS)", ''],
  ['if/if_request_ctrl', "(open_now == 2'd0) || (open_in_flash == i_in_flash[NEXT])", "1'b1", '',
    'a program only gets to the other memory with a jump, and that clears everything'],
  ['if/if_request_ctrl', '!stopped_now && room', 'room', ''],
  ['if/if_request_ctrl', "i_handler_ready ? 2'd0 : open;", 'open;', '', 'nothing is open when a handler starts'],
  ['if/if_request_ctrl', 'stopped_now || fault[NEXT] ||', 'stopped_now ||', ''],
  ['if/if_next_addr', 'i_redirect_vec && !i_new_fault', 'i_redirect_vec', ''],
  ['if/if_aligner', 'fault_first ? pc : pc_plus_2', 'pc', ''],
  ['if/if_aligner', 'o_fault || upper || is_long', 'o_fault || is_long', ''],
  ['if/if_icache', 'if (hit)          older[set] <= !hit_way;', '', 'if_icache'],
  ['if/if_icache', '!invalidate_later && !i_invalidate;', "1'b1;", 'if_icache',
    'the end of the refill clears everything anyway'],
  ['if/if_icache', '&& word_ok[hit_way]', '', 'if_icache'],
  ['if/if_icache', '!line_error && !i_refill_err', "1'b1", 'if_icache'],
  ['if/if_prefetch_fifo', "((count == 2'd1) && i_push)", "1'b0", ''],
  ['if/if_next_addr', 'else if (!i_accepted)', "else if (1'b0)", ''],
  ['if/if_prefetch_fifo', "count <= {1'b0, i_target_fault};", "count <= 2'd0;", ''],
  ['if/if_stage', 'assign o_itcm_rom_sel = in_rom[i_redirect_valid];', 'assign o_itcm_rom_sel = in_rom[NEXT];', ''],

  // ID
  ['id/id_fwd_mux', "  if (hit_ex)\n", "  if (hit_ex && !hit_mem)\n", 'id_stage'],
  ['id/id_hazard_unit', '(i_uses_rs3 && (i_rs3 == i_ex_rd))', "1'b0", 'id_stage'],
  ['id/id_exception', 'i_ctrl.csr_en && user_mode && (csr_needs_m || counter_closed)', 'i_ctrl.csr_en && user_mode && csr_needs_m', 'id_stage'],

  // EX
  ['ex/ex_stage', '&& !i_ex_flush && !i_ex_kill;', '&& !i_ex_flush;', ''],
  ['ex/ex_stage', '!o_ex_busy && !i_mem_waits', '!o_ex_busy', ''],
  ['ex/ex_stage', 'assign o_fflags_we = leaves_ex && ctrl.fp_en;', 'assign o_fflags_we = real_instr && ctrl.fp_en;', ''],
  ['ex/ex_stage', 'send && ctrl.reg_write && !exc.valid', 'send && ctrl.reg_write', ''],
  ['ex/ex_branch_unit', 'sum[0] && !i_jalr', 'sum[0]', ''],
  ['ex/ex_divider', " && (i_b != 32'd0)", '', 'ex_muldiv'],
  ['ex/ex_alu', '$signed(i_a) >>> shamt', 'i_a >> shamt', ''],
  ['ex/ex_multiplier', 'a_signed = (i_op != MD_MULHU)', 'a_signed = (i_op == MD_MUL) || (i_op == MD_MULH)', 'ex_muldiv'],
  ['ex/ex_branch_unit', 'assign less_unsigned = (i_rs1 < i_rs2);', 'assign less_unsigned = less;', ''],
  ['ex/fpu/fpu_mul_add', "moved[23:0] != '0}", "1'b0}", 'ex_fpu'],
  ['ex/fpu/fpu_mul_add', 's2_signed.sign = (i_rm == RM_RDN);', '', 'ex_fpu'],
  ['ex/fpu/fpu_round', '!now.reaches_normal && ', '', 'ex_fpu'],
  ['ex/fpu/fpu_div_sqrt', 'exact.sticky = rest_left;', "exact.sticky = 1'b0;", 'ex_fpu'],
  ['ex/fpu/fpu_mul_add', 'negative ? -total[75:0]', 'negative ? ~total[75:0]', 'ex_fpu'],

  // MEM
  ['mem/lsu', '(!open || answer_ok);', '!open;', ''],
  ['mem/lsu', '(!open || answer_ok);', '(!open || i_data_rsp.rvalid);', '',
    'an instruction that fails in MEM already blocks the one in EX'],
  ['mem/lsu', "if (tracker.is_lr && answer_ok)\n   begin\n    sc_blocked", "if (1'b0)\n   begin\n    sc_blocked", ''],
  ['mem/lsu', 'else if (i_clear_reservation)', "else if (1'b0)", ''],
  ['mem/lsu', '(send_second && two_words) ? addr_2 : i_req.addr', 'i_req.addr', ''],
  ['mem/lsu', '(i_mprv && (i_priv_mode == PRIV_M)) ? i_mpp : i_priv_mode', 'i_priv_mode', ''],
  ['mem/lsu', 'open ? i_data_rsp.rdata : first_data', 'i_data_rsp.rdata', '',
    'the memories take the write of an atomic at once'],
  ['mem/lsu_split', 'broken[7] = o_two_words && !pmp_ok_2;', "broken[7] = 1'b0;", ''],
  ['mem/lsu_split', 'broken[2] = o_two_words && (region_2 != region_1);', "broken[2] = 1'b0;", '',
    'no two memories are neighbours in this memory map'],
  ['mem/lsu_request_fsm', "if (i_first_error)                next_state = IDLE;\n     else if", 'if', ''],
  ['mem/mem_stage', 'i_ex_mem.reg_write && !exc.valid', 'i_ex_mem.reg_write', ''],
  ['mem/lsu', 'o_data_req.lock    = is_amo;', "o_data_req.lock    = 1'b0;", ''],
  ['mem/lsu', 'o_data_req.machine = (check_mode == PRIV_M);', 'o_data_req.machine = (i_priv_mode == PRIV_M);', ''],

  // WB
  ['wb/trap_unit', 'i_mem_wb.sys.mret && !i_mem_wb.exc.valid', 'i_mem_wb.sys.mret', '', 'the trap goes first anyway'],
  ['wb/trap_unit', "(i_priv_mode == PRIV_M) ? i_csrs.active_level : 8'd0", 'i_csrs.active_level', ''],
  ['wb/trap_unit', "{6'd0, accepted.id}", "{6'd0, i_irq.id}", ''],
  ['wb/csr_file', "if (mpp != PRIV_M) mprv <= 1'b0;", '', ''],
  ['wb/csr_file', "addr_locked[i] = 1'b1;", 'addr_locked[i] = addr_locked[i];', ''],
  ['wb/csr_file', 'fflags <= fflags | i_fflags;', 'fflags <= i_fflags;', ''],
  ['wb/csr_file', "mpie           <= 1'b1;", 'mpie           <= mpie;', ''],
  ['wb/csr_file', '&& !i_core_sleep', '', ''],
  ['wb/csr_file', '(i_irq.level > mnxti_threshold)', "1'b1", ''],
  ['wb/trap_unit', "(i_priv_mode == PRIV_M) ? i_csrs.mintthresh   : 8'd0", 'i_csrs.mintthresh', ''],
  ['wb/trap_unit', '((i_priv_mode != PRIV_M) || i_csrs.mie)', 'i_csrs.mie', ''],
  ['wb/wb_stage', '(i_mem_wb.valid && !o_trap_valid)', '(i_mem_wb.valid)', ''],

  // Pipeline controller
  ['ctrl/pipeline_ctrl', 'mem_stops || wb_stops', 'mem_stops', ''],
  ['ctrl/pipeline_ctrl', '&& !i_lsu_seq_busy && !o_ex_kill', '&& !o_ex_kill', ''],
  ['ctrl/pipeline_ctrl', '&& !i_lsu_seq_busy && !o_ex_kill', '&& !i_lsu_seq_busy', ''],
  ['ctrl/pipeline_ctrl', '(hold_ex || o_ex_flush)', 'hold_ex', ''],
  ['ctrl/pipeline_ctrl', 'i_ex_fence_i || i_ex_pmp_write;', 'i_ex_fence_i;', ''],
  ['ctrl/pipeline_ctrl', 'if (current_state == RUN) saved_pc', 'saved_pc', ''],
  ['ctrl/pipeline_ctrl', '&& !i_ex_mem.valid && !i_trap_valid', '&& !i_trap_valid', ''],
  ['ctrl/pipeline_ctrl', 'assign o_icache_inv = i_ex_fence_i;', "assign o_icache_inv = 1'b0;", ''],
  ['ctrl/pipeline_ctrl', 'i_if_idle && !i_id_ex.valid;', 'i_if_idle;', '', 'a WFI has already emptied EX'],

  // Interrupt controller and timer
  ['irq/clic', 'wins_3 = (p3.strength >= p2.strength)', 'wins_3 = (p3.strength > p2.strength)', 'clic'],
  ['irq/clic', '(settings[i].level > i_active)', '(settings[i].level >= i_active)', 'clic'],
  ['irq/clic', "if (i_ack)               waiting[i_ack_id] <= 1'b0;", '', 'clic'],
  ['irq/mtimer', '(mtime_next >= mtimecmp_now)', '(mtime_next > mtimecmp_now)', ''],
  ['irq/clic', 'wins_1 = (p1.strength >= p0.strength);', 'wins_1 = (p1.strength > p0.strength);', 'clic'],
  ['irq/clic', '(settings_next[4*g+a].level >= settings_next[4*g+b].level)', '(settings_next[4*g+a].level > settings_next[4*g+b].level)', 'clic'],
  ['irq/clic', 'settings_next[4*g+a].level >= settings_next[4*g+b].level', 'settings[4*g+a].level >= settings[4*g+b].level', 'clic'],

  // Memories
  ['memories/tcm_ram', '&& !(part_write && read.failed)', '', 'ecc'],
  ['memories/tcm_ram', '|| write_failed', '', 'ecc'],
  ['memories/itcm', 'assign o_if_gnt = !i_lsu_req.req;', "assign o_if_gnt = 1'b1;", ''],
  ['memories/tcm_ram', "(i_be == 4'b1111) || word_is_read", "1'b1", 'ecc'],
  ['memories/itcm', 'ITCM_BASE | {', '{', ''],
  ['memories/dtcm', 'DTCM_BASE | {', '{', ''],
  ['memories/itcm', 'assign o_lsu_rsp.err    = ram_err && !from_rom;', "assign o_lsu_rsp.err    = 1'b0;", ''],
  ['memories/itcm', 'assign o_if_err         = ram_err && !from_rom;', "assign o_if_err         = 1'b0;", ''],

  // Bus bridge
  ['bus/obi_to_ahb', '(waited == TIMEOUT)', '(waited == TIMEOUT-1)', 'bus_bridge'],
  ['bus/obi_to_ahb', 'i_hresp || first_error || timeout', 'i_hresp || timeout', 'bus_bridge'],
  ['bus/obi_to_ahb', 'first.lock    = i_req.lock;', "first.lock    = 1'b0;", 'bus_bridge'],

  // Shared parts
  ['common/pmp_checker', '(word < i_pmp.addr[i])', '(word <= i_pmp.addr[i])', 'pmp'],
  ['common/pmp_checker', '!found || !rule.lock || has_rights', "1'b1", 'pmp'],
  ['common/ecc_pkg', "32'h007F_E007", "32'h007F_E006", 'ecc'],
  ['common/pmp_checker', '((i == 0) || !below[(i == 0) ? 0 : i-1])', "1'b1", 'pmp'],
];

// -----------------------------------------------------------------------------
// The tests, the fast ones first. A bug is found when one of them fails.
// -----------------------------------------------------------------------------

const BLOCK_TESTS = {
  if_icache:  ['tb_if_icache'],
  id_stage:   ['tb_id_stage', '+cycles=30000'],
  ex_fpu:     ['tb_ex_fpu', `+vectors=${OUT}/ex_fpu.txt`],
  ex_muldiv:  ['tb_ex_muldiv'],
  bus_bridge: ['tb_obi_to_ahb'],
  clic:       ['tb_clic'],
  ecc:        ['tb_ecc'],
  pmp:        ['tb_pmp', `+vectors=${MADE}/pmp.txt`],
};

const CORE_TESTS = ['core_corner_cases', 'core_page', ...[1, 2, 3, 4, 5, 6].map(seed => `core_random_${seed}`)];

for (const name of ['pmp', ...CORE_TESTS]) {
  if (!fs.existsSync(`${MADE}/${name}.txt`)) {
    console.log(`STOPPED: ${name}.txt is missing. Run "node tb/run.js" first.`);
    process.exit(1);
  }
}
fs.mkdirSync(OUT, {recursive: true});
must(process.execPath, ['tb/ex/fpu_ref.js', `${OUT}/ex_fpu.txt`, 6000, 5].map(String));

// -----------------------------------------------------------------------------
// Plant one bug and run the tests until one of them fails
// -----------------------------------------------------------------------------

const missed = [];
let   found  = 0;

// Windows sometimes keeps a folder busy after the program in it has ended. That is no
// reason to stop.
function clear(folder) {
  try {
    fs.rmSync(folder, {recursive: true, force: true, maxRetries: 5, retryDelay: 200});
  } catch (error) {
    console.log(`could not delete ${folder}`);
  }
}

async function plant(number) {
  const [file, text, bug, block, harmless] = BUGS[number];
  const folder = `${OUT}/${number}`;
  const target = `${folder}/rtl/${file}.sv`;
  const report = result => console.log(`${String(number).padStart(3)}  ${file.padEnd(24)} ${result}`);

  fs.cpSync('rtl', `${folder}/rtl`, {recursive: true});

  const design = fs.readFileSync(target, 'utf8').replace(/\r\n/g, '\n');
  if (!design.includes(text)) {
    missed.push(number);
    return report('THIS TEXT IS NOT IN THE DESIGN: ' + text);
  }
  fs.writeFileSync(target, design.replace(text, () => bug));

  await run(tool('vlib'), ['work'], folder);
  const compiled = await run(tool('vlog'), ['-sv', '-quiet', '-work', 'work', '-f', 'rtl/rv_rt.f', ...BENCHES.map(full)], folder);
  if (!compiled.ok) {
    missed.push(number);
    return report('DOES NOT COMPILE');
  }

  const tests = [...(block ? [[block, ...BLOCK_TESTS[block]]] : []),
                 ...CORE_TESTS.map(name => [name, 'tb_core_golden', `+golden=${MADE}/${name}.txt`])];
  let winner = null;
  for (const [name, bench, ...options] of tests) {
    const {output} = await run(tool('vsim'), ['-c', '-quiet', '-lib', 'work', ...options, bench, ...UNTIL_END], folder);
    if (!passed(bench, output)) { winner = name; break; }
  }
  clear(folder);

  if (winner) {
    found++;
    report('found by ' + winner);
  } else if (harmless) {
    report('harmless: ' + harmless);
  } else {
    missed.push(number);
    report('NOT FOUND: ' + text);
  }
}

os.setPriority(os.constants.priority.PRIORITY_BELOW_NORMAL);     // the simulators get it too

const wanted  = process.argv.slice(2).map(Number);
const numbers = wanted.length > 0 ? wanted : BUGS.map((_, number) => number);

forAll(numbers, 4, plant).then(() => {
  clear(OUT);
  console.log(`${found} of ${numbers.length} bugs found, ${numbers.length - found - missed.length} harmless, ${missed.length} missed ${missed.join(' ')}`);
  process.exit(missed.length);
});
