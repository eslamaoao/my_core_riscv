// -----------------------------------------------------------------------------
// File   : adapter.js
// Owner  : Eslam Ashraf
// Brief  : Lets the HTML core explorer follow the RTL simulation
// -----------------------------------------------------------------------------
// The live view (index.html) loads this file into the explorer page. Normally the page makes new
// clock cycles with its own model. Here they come from the UVM environment, one after the other.
// So a few functions of the page get a new meaning:
//
//   record, extend   take the cycles that have arrived, and never make new ones
//   step, beat       "Next" and "Play": at the newest cycle they wait for the next one
//   forward          runs until something happens. Jump to, breakpoints and the console use it
//   inject           the UVM environment raises an interrupt line in the RTL
//   load, runText, change, openEditor    are refused: the program belongs to the test
//
// All of them wait in the same way: more(n) asks the simulator for n cycles.
//
// Everything else of the page works as usual: the picture, the waves, the registers, and going
// back in time.
// -----------------------------------------------------------------------------

(function () {
  const {Stepper} = globalThis.stepper;

  let stepper = null;                  // does the cycles of the RTL in the model of the page
  let program = null;
  let queue   = [];                    // cycles that have arrived and are not in the page yet
  let waiting = null;                  // {n, done}: somebody waits for n cycles
  let opening = false;                 // a new program waits for its first cycle
  let andPlay = false;                 // press Play as soon as it is open
  let over    = false;                 // no more cycles will come for this program

  const live = globalThis.live = {
    // The live view puts its functions here.
    hooks: {cycle() {}, ask() {}, irq() {}},

    // A new program, with the cycles that were already simulated
    open({title, source, cfg, inputs}) {
      play(false);
      endJob('gone');
      if (waiting) waiting.done('gone');
      program = {id: 'live', t: title, src: source, cfg, n: 1};
      queue   = inputs.slice();
      waiting = null;
      opening = true;
      andPlay = false;
      over    = false;
      live.mark([]);
      if (queue.length === 0) live.hooks.ask(1);
      look();
    },

    // One more cycle has arrived.
    cycle(input) {
      queue.push(input);
      look();
    },

    // The connection was lost for a moment. "inputs" has all cycles of the program.
    again(inputs) {
      const known = (opening ? 0 : sim.trace.length) + queue.length;
      queue.push(...inputs.slice(known));
      look();
      if (opening) live.hooks.ask(1);
      if (waiting) live.hooks.ask(waiting.n - queue.length);
    },

    // No more cycles will come for this program.
    stop() {
      const follows = playing && v >= newest();
      over = true;
      look();
      play(false);
      if (follows) goto(newest(), 0);
    },

    // Goes to a cycle. Infinity is the newest one.
    show(c) {
      play(false);
      endJob('gone');
      take(Infinity);
      goto(c, 0);
    },

    // RTL and page differ in cycle c. Whoever follows the simulation goes there at once.
    differs(c) {
      if (playing || job.now || v >= newest()) live.show(c);
    },

    run: on => { if (opening) andPlay = on; else play(on); },

    // A line in the console of the page. {41} in the text is a link to cycle 42, because the page
    // counts from 1.
    print: (text, kind) => print(text, kind),

    // Paints parts of the picture red: names of blocks, or "pr:ID/EX" for a pipeline register
    mark(places) {
      document.querySelectorAll('[data-live]').forEach(part => delete part.dataset.live);
      for (const place of places) {
        document.querySelectorAll(`#core [data-id="${place}"], #blk [data-id="${place}"]`).forEach(part => { part.dataset.live = 'bad'; });
      }
    },

    // Opens the explanation of a block
    explain: place => { if (sel !== place) pick(place); },
  };

  // ===========================================================================
  // 1. Cycles come in
  // ===========================================================================

  const AT_ONCE = 50;                                               // cycles in one request to the simulator
  const newest  = () => sim.trace.length - 1;

  // Waits until n more cycles are here. The answer is one of these words:
  //   here   there are new cycles. When the program is over, it can be fewer than n
  //   end    the program is over, and there are no new cycles
  //   gone   somebody else waits now
  function more(n) {
    if (opening) return 'gone';
    if (waiting) waiting.done('gone');
    return new Promise(done => {
      waiting = {n, done};
      if (queue.length < n && !over) live.hooks.ask(n - queue.length);
      look();
    });
  }

  // Something has arrived. Is it enough for the one who waits?
  function look() {
    if (opening) {
      if (queue.length > 0) begin();
    } else if (waiting && (queue.length >= waiting.n || over)) {
      const {done} = waiting;
      waiting = null;
      done(take(Infinity) > 0 ? 'here' : 'end');
    }
  }

  function begin() {
    opening = false;
    if (!start(program, 0, [])) return;                             // start() calls record()
    nameIt(program);
    goto(newest(), 0);
    if (andPlay) play(true);
  }

  // Puts cycles from the queue into the page
  function take(n) {
    if (!stepper || stepper.sim !== sim) stepper = new Stepper(sim);
    let taken = 0;
    for (; taken < n && queue.length > 0; taken++) {
      const input = queue.shift();
      const x     = stepper.step(input);
      index(x);
      live.hooks.cycle(x, input);
    }
    return taken;
  }

  // ===========================================================================
  // 2. Functions of the page with a new meaning
  // ===========================================================================

  record = () => take(Infinity);
  extend = n  => take(n);
  atEnd  = () => false;

  const pageGoto = goto;
  goto = (c, T) => { if (sim.trace.length > 0) pageGoto(Math.min(c, newest()), T); };

  const itIsOver = () => { play(false); toast('The program is over'); };

  // Next, and the arrow keys
  const pageStep = step;
  step = async n => {
    const from = v;
    const to   = v + n;
    if (to <= newest())           return pageStep(n);
    if (to - newest() > AT_ONCE)  return arrive(await forward({to, stops: false}));
    play(false);
    endJob('gone');
    const answer = await more(to - newest());
    if (answer === 'end')                 itIsOver();
    if (answer === 'here' && v === from)  goto(to, n > 1 ? 0 : .75);
  };

  // While it plays: one cycle, or many when nobody could see every single one
  beat = async () => {
    const seconds = CYCLE / mult;                                   // for one cycle
    const fast    = seconds < .05;
    if (v >= newest()) {
      const answer = await more(fast ? Math.ceil(.032 / seconds) : 1);
      if (answer === 'end')   return itIsOver();
      if (answer === 'gone')  return;
    }
    if (!playing) return;

    const from = v;
    let   c    = v;
    let   hit  = null;                                              // a breakpoint
    do { c++; hit = hitAt(c); } while (fast && !hit && c < newest());

    v = c;
    const time = fast ? .016 : Math.max(.05, seconds * (mult >= 8 ? 1 : pace())); // pace() looks at cycle v
    v = from;
    goto(c, fast ? 0 : Math.min(.95, time * .62));
    clearTimeout(play.t);
    play.t = setTimeout(beat, time * 1000);
    if (hit) { play(false); stopped(hit); }
  };

  // Runs until something happens. The page says what the arguments and the answer mean.
  forward = async ({to = Infinity, test = null, stops = true, what = 'Running'} = {}) => {
    play(false);
    endJob('gone');

    const from = v;
    let   c    = v;
    let   why  = '';
    let   hit  = null;

    // The Stop button and Esc write the reason into job.now.stop.
    let   tell;
    const button = new Promise(done => { tell = done; });
    const mine   = job.now = {set stop(reason) { tell(reason); }};
    const bar    = setInterval(() => showJob((c - from) / (to - from), `${what}: RTL cycle ${num(c + 1)}`), 200);

    try {
      while (!why) {
        if (c >= to) {
          why = 'there';
        } else if (c < newest()) {
          c++;
          hit = stops && hitAt(c);
          if (hit)                  why = 'stop';
          else if (test && test(c)) why = 'test';
        } else {
          const answer = await Promise.race([button, more(Math.min(to - c, AT_ONCE))]);
          if (answer !== 'here') why = answer;
        }
      }
    } finally {
      clearInterval(bar);
      if (job.now === mine) job.now = null;
      if (!job.now)         showJob();
    }
    if (why === 'user') live.hooks.ask(0);                          // the simulator stops too
    return {why, c, hit, moved: v !== from};
  };

  // The program belongs to the test, and what the RTL has done cannot be done again in another way.
  const NO = 'The live view shows only the running simulation';
  load       = ()   => toast(NO);
  openEditor = open => { if (open) throw NO; };
  runText    = ()   => { throw NO; };
  change     = ()   => { throw 'The RTL has already done it. This cannot be taken back'; };

  // ===========================================================================
  // 3. Interrupts
  // ===========================================================================

  // As soon as possible, or in cycle c. The testbench needs two cycles to raise a line.
  inject = ({t, id, c}) => {
    const first = newest() + queue.length + 3;
    if (t !== 'irq')                      throw 'Only interrupts can be sent to the RTL';
    if (c !== undefined && c < first)     throw `This is too late. The first cycle that still works is ${num(first + 1)}`;
    live.hooks.irq(id, c);
  };

  buildInject = () => {
    const sources = Object.entries(sim.s.clic.src);
    $('#injpop').innerHTML = '<h4>UVM raises a line in the RTL</h4>' + (sources.map(([line, {level}]) =>
      `<button class="it" data-irq="${line}"><span>Interrupt line ${line}</span><span class="dim">level ${level}</span></button>`).join('') ||
      '<div class="f dim">This program listens to no interrupt.</div>');
    $('#injpop').onclick = click => {
      const button = click.target.closest('button');
      if (!button) return;
      const line = +button.dataset.irq;
      inject({t: 'irq', id: line});
      did('force irq ' + line);
      closeMenus();
      toast(`Line ${line} goes up in the next cycles. Press Play or Next.`);
    };
  };

  // ===========================================================================
  // 4. The controls
  // ===========================================================================

  // The picture gets as much room as possible. So the live view leaves out what does not belong to
  // it: other programs, settings, and the views that run programs of their own.
  $('#spd').insertAdjacentHTML('beforeend', '<option value="4000">max speed</option>');
  $('#injm > button').textContent = 'Interrupt \u25be';
  $('#bar').append($('#fitb'), $('#dockb'));

  document.head.insertAdjacentHTML('beforeend', `<style>
    #scenbtn { pointer-events: none; }
    #scenbtn span, #editb, #setm, #keyb, #look, [data-v="arch"], [data-v="check"], [data-v="notes"], [data-choice] { display: none !important; }
    #spd { width: 100px; } #cyc { min-width: 100px; }
    @media (max-width: 900px) {
      .tabs { order: 0; flex-basis: auto; } #ribwrap { flex: 1 1 240px; } #fitb, #dockb { order: 10; } #panel { height: 30vh; }
    }
    [data-live] .bx, [data-live] .b { stroke: var(--red) !important; stroke-width: 4 !important; fill: var(--red-l) !important; }
  </style>`);
})();
