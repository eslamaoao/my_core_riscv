// -----------------------------------------------------------------------------
// File   : adapter.js
// Owner  : Eslam Ashraf
// Brief  : Lets the HTML core explorer follow the RTL simulation
// -----------------------------------------------------------------------------
// The live view (index.html) loads this file into the explorer page. Normally the page runs its
// own model ahead and then plays it. Here the cycles come from the UVM environment, one after
// the other. So a few functions of the page get a new meaning:
//
//   record, extend   take the cycles that have arrived, and never invent new ones
//   beat, step       at the newest cycle they ask the simulator for the next one
//   runTo            the simulator runs until it happens
//   inject           the UVM environment raises an interrupt in the RTL
//
// Everything else of the page works as usual: the picture, the waves, the registers, and going
// back in time.
// -----------------------------------------------------------------------------

(function () {
  const {Stepper} = globalThis.stepper;

  let stepper = null;                  // does the cycles of the RTL in the model of the page
  let program = null;
  let queue   = [];                    // cycles that have arrived and are not in the trace yet
  let waiting = null;                  // {n, then}: we have asked for n cycles
  let opening = false;                 // a new program waits for its first cycle
  let andPlay = false;                 // press Play as soon as it is open
  let search  = 0;                     // number of the last "jump to"

  const live = globalThis.live = {
    // The live view puts its functions here.
    hooks: {cycle() {}, ask() {}, irq() {}},

    // A new program, with the cycles that were already simulated
    open({title, source, cfg, inputs}) {
      play(false);
      search++;
      waiting = null;
      opening = true;
      andPlay = false;
      queue   = inputs.slice();
      program = {id: 'live', t: title, src: source, cfg, n: 1};
      live.mark([]);
      if (queue.length > 0) begin();
      else                  ask(1, begin);
    },

    // One more cycle has arrived.
    cycle(input) {
      queue.push(input);
      if (waiting && queue.length >= waiting.n) finish();
    },

    // The connection was lost for a moment. "inputs" has all cycles of the program.
    again(inputs) {
      const known = opening ? 0 : sim.trace.length;
      inputs.slice(known + queue.length).forEach(live.cycle);
      if (waiting) live.hooks.ask(waiting.n - queue.length);
    },

    // No more cycles will come for this program.
    stop() {
      if (waiting) finish();
      play(false);
    },

    show:   c  => { play(false); goto(c, 0); },
    run:    on => { if (opening) andPlay = on; else play(on); },
    newest: () => newest(),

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

  const newest = () => sim.trace.length - 1;

  function begin() {
    opening = false;
    if (!start(program, 0, [])) return;                             // start() calls record()
    $('#scenbtn b').textContent = program.t;
    goto(newest(), 0);
    if (andPlay) play(true);
  }

  function take(n) {
    if (!stepper || stepper.sim !== sim) stepper = new Stepper(sim);
    for (; n > 0 && queue.length > 0; n--) {
      const input = queue.shift();
      const x     = stepper.step(input);
      index(x);
      live.hooks.cycle(x, input);
    }
  }

  function ask(n, then) {
    waiting = {n, then};
    if (queue.length >= n) setTimeout(() => { if (waiting) finish(); }, 0);
    else                   live.hooks.ask(n - queue.length);
  }

  function finish() {
    const {then} = waiting;
    waiting = null;
    if (then !== begin) take(Infinity);
    then();
  }

  // ===========================================================================
  // 2. Functions of the page with a new meaning
  // ===========================================================================

  record = () => take(Infinity);
  extend = n  => take(n);
  atEnd  = () => false;

  const pageGoto = goto;
  goto = (c, T) => { if (sim.trace.length > 0) pageGoto(Math.min(c, newest()), T); };

  // The next beat while it plays
  beat = () => {
    if (!playing) return;
    if (v < newest())  advance();                                   // in the past: just go on
    else if (waiting)  play.t = setTimeout(beat, 50);               // the last "Next" is not here yet
    else               ask(Math.max(1, Math.round(.032 * mult / CYCLE)), () => { if (playing) advance(); else goto(newest(), 0); });
  };

  function advance() {
    const seconds = CYCLE / mult;
    if (seconds < .05) {                                            // too fast to see every one
      goto(newest(), 0);
      play.t = setTimeout(beat, 16);
      return;
    }
    const before = v;
    v = before + 1;
    const time = Math.max(.05, seconds * (mult >= 8 ? 1 : pace())); // the page looks at cycle v
    v = before;
    goto(before + 1, Math.min(.95, time * .62));
    play.t = setTimeout(beat, time * 1000);
  }

  const pageStep = step;
  step = n => {
    const missing = v + n - newest();
    if (missing <= 0) return pageStep(n);
    if (waiting)      return;                                       // it is already coming
    const c = v + n;
    play(false);
    ask(missing, () => goto(c, n > 1 ? 0 : .75));
  };

  runTo = async k => {
    const [, , wanted] = RUNTO.find(row => row[1] === k) || [];
    const happens = c => {
      const x = sim.trace[c], y = sim.trace[c - 1];
      if (k === 'b') { const old = v; v = c; const stop = stopAt(); v = old; return stop; }
      return k === 'f' || k === 'm' ? wanted(x) : wanted(x) && !wanted(y);
    };

    play(false);
    if (k === 'b' && !bps.size)  return toast('No breakpoint yet. Click left of a line in the program to set one.');
    if (k !== 'b' && !wanted)    return toast('This works only with the programs of the page');
    if (waiting)                 return;

    const job = ++search;
    for (let c = v + 1; c < v + 5000; c++) {
      if (c > newest()) await new Promise(done => ask(20, done));
      if (job !== search)  return;                                  // the user wants something else
      if (c > newest())    break;                                   // the program is over
      if (happens(c))      return goto(c, 0);
    }
    toast('It did not happen in this program');
  };

  inject = event => {
    if (event.t === 'irq') live.hooks.irq(event.id);
    else                   setTimeout(() => toast('Only interrupts can be sent to the RTL'), 0);
  };

  buildInject = () => {
    const sources = Object.entries(sim.s.clic.src);
    $('#injpop').innerHTML = '<h4>UVM raises a line in the RTL</h4>' + (sources.map(([line, {level}]) =>
      `<button class="it" data-irq="${line}"><span>Interrupt line ${line}</span><span class="dim">level ${level}</span></button>`).join('') ||
      '<div class="f dim">This program listens to no interrupt.</div>');
    $('#injpop').onclick = click => {
      const button = click.target.closest('button');
      if (!button) return;
      inject({t: 'irq', id: +button.dataset.irq});
      closeMenus();
      toast(`Line ${button.dataset.irq} goes up in the next cycles. Press Play or Next.`);
    };
  };

  // ===========================================================================
  // 3. The controls
  // ===========================================================================

  // The picture gets as much room as possible. So the live view leaves out what does not belong to
  // it: other programs, settings, and the views that run programs of their own.
  $('#spd').insertAdjacentHTML('beforeend', '<option value="4000">max speed</option>');
  $('#injm > button').textContent = 'Interrupt \u25be';
  $('#bar').append($('#fitb'), $('#dockb'));
  load = () => toast('The live view shows only the running simulation');

  document.head.insertAdjacentHTML('beforeend', `<style>
    #scenbtn { pointer-events: none; }
    #scenbtn span, #editb, #setm, #keyb, #look, [data-v="arch"], [data-v="check"], [data-v="notes"], [data-choice] { display: none !important; }
    #spd { width: 88px; } #cyc { min-width: 100px; }
    @media (max-width: 900px) {
      .tabs { order: 0; flex-basis: auto; } #ribwrap { flex: 1 1 240px; } #fitb, #dockb { order: 10; } #panel { height: 30vh; }
    }
    [data-live] .bx, [data-live] .b { stroke: var(--red) !important; stroke-width: 4 !important; fill: var(--red-l) !important; }
  </style>`);
})();
