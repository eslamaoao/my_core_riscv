// -----------------------------------------------------------------------------
// File   : server.js
// Owner  : Eslam Ashraf
// Brief  : Shows the running RTL simulation in the HTML core explorer
// -----------------------------------------------------------------------------
// It runs inside html_model.js, between the simulator and the browser:
//
//   simulator  <-- one clock cycle -->  html_model.js  -- the same cycle -->  browser
//                                        this server   <-- "2 more cycles" --
//
// The browser gets what happens outside the core in every cycle (interrupts, waiting cycles,
// bit errors), and does the same cycle with the same model. So it can show everything that the
// page knows, and not only the compared signals.
//
// The simulator only goes on when the browser has asked for it. That is why the simulation
// stops at once when you press Pause.
//
//   GET  /            the live view
//   GET  /events      everything that happens, as server-sent events
//   POST /more?n=5    the simulator may do 5 more cycles. 0 stops it
//   POST /irq?line=16 the UVM environment raises an interrupt line. With &at=299 in this cycle
//   POST /next        the user has seen enough of this program
// -----------------------------------------------------------------------------

const http = require('http');
const fs   = require('fs');
const path = require('path');

const ROOT  = path.join(__dirname, '../..');
const FILES = {
  '/':             ['dv/live/index.html', 'text/html'],
  '/adapter.js':   ['dv/live/adapter.js', 'text/javascript'],
  '/stepper.js':   ['dv/model/stepper.js', 'text/javascript'],
  '/fpu_ref.js':   ['tb/ex/fpu_ref.js', 'text/javascript'],
  '/explorer':     ['docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html', 'text/html'],
};

// Closing the browser ends the simulation, after this time in ms. Loading the page again is
// faster than that.
const PATIENCE = 5000;

exports.start = function (port) {
  const browsers = new Set();          // open connections
  let allowed    = 0;                  // cycles that the simulator may still do
  let goOn       = null;               // to call when the simulator may go on
  let programs   = [];                 // the one that the user looks at, and the next one, if the
                                       // simulator has already loaded it
  let number     = 0;                  // of the last program
  let test       = [];                 // the name of the test
  let raised     = [];                 // {line, at}: interrupt lines that the user wants to raise
  let ended      = false;

  const write  = (browser, message) => browser.write(`data: ${JSON.stringify(message)}\n\n`);
  const send   = message => browsers.forEach(browser => write(browser, message));
  const newest = () => programs[programs.length - 1];

  const wake = () => {
    const work = goOn;
    goOn = null;
    if (work) setImmediate(work);
  };

  // What the browser wants
  const ORDERS = {
    '/more': query => { allowed = Math.max(0, Math.min(5000, +query.get('n') || 0)); wake(); },
    '/irq':  query => { const line = +query.get('line'); if (line >= 0 && line < 64) raised.push({line, at: +query.get('at') || 0}); },
    '/next': ()    => { if (programs.length > 1) programs.shift(); },
  };

  const server = http.createServer((request, response) => {
    const url = new URL(request.url, 'http://localhost');

    if (url.pathname === '/events') {
      response.writeHead(200, {'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store'});
      browsers.add(response);
      programs.forEach(program => write(response, program));        // everything so far
      if (ended) write(response, {type: 'end'});
      request.on('close', () => {
        browsers.delete(response);
        setTimeout(() => { if (browsers.size === 0) process.exit(0); }, PATIENCE);
      });
      return;
    }
    if (request.method === 'POST' && ORDERS[url.pathname]) {
      ORDERS[url.pathname](url.searchParams);
      response.writeHead(204).end();
      return;
    }
    const file = FILES[url.pathname];
    if (!file) { response.writeHead(404).end(); return; }
    response.writeHead(200, {'Content-Type': file[1] + '; charset=utf-8', 'Cache-Control': 'no-store'});
    response.end(fs.readFileSync(path.join(ROOT, file[0])));
  });
  server.listen(port, '127.0.0.1');

  return {
    // The simulator has loaded a program.
    load(title, source, cfg) {
      programs.push({type: 'load', number: ++number, title, source, cfg, inputs: [], messages: test.slice()});
      allowed = 0;                     // the rest was meant for the program before
      raised  = [];
      send(newest());
    },

    // Must the simulator wait? Then "work" is called later.
    mustWait(work) {
      if (allowed > 0) return false;
      goOn = work;
      return true;
    },

    // Does the browser already want the next cycle?
    goesOn: () => allowed > 0,

    // One clock cycle is done.
    cycle(input) {
      if (allowed > 0) allowed--;
      newest().inputs.push(input);
      send({type: 'cycle', input});
    },

    // A message of the scoreboard
    say(text) {
      if (text.startsWith('test ')) test = [text];
      if (programs.length > 0) newest().messages.push(text);
      send({type: 'say', text});
    },

    // Which interrupt lines must go up now? The answer is two 32-bit numbers. The testbench needs
    // two cycles until a line is really up.
    raised() {
      const next  = newest().inputs.length + 1;
      const lines = [0, 0];
      for (const {line, at} of raised) if (at <= next) lines[line >> 5] |= 1 << (line & 31);
      raised = raised.filter(({at}) => at > next);
      return lines.map(word => word >>> 0);
    },

    // The simulation is over. The server stays until the browser is closed, because the user
    // can still look at every cycle.
    end() {
      ended = true;
      send({type: 'end'});
      if (browsers.size === 0) process.exit(0);
    },
  };
};
