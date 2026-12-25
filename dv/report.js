// -----------------------------------------------------------------------------
// File   : report.js
// Owner  : Eslam Ashraf
// Brief  : Makes one HTML page out of the results and the coverage of all tests
// -----------------------------------------------------------------------------
// Every test writes a file coverage.txt (see cover_pkg.sv):
//
//   POINT|name|question
//   BIN|name|how often|reason, if it can not happen
//
// This script adds the numbers of all tests. dv/run.js calls it.
// -----------------------------------------------------------------------------

const fs = require('fs');

// =============================================================================
// 1. Put the coverage of all tests together
// =============================================================================

function readCoverage(tests) {
  const points = new Map();

  for (const {folder} of tests) {
    const file = `${folder}/coverage.txt`;
    if (!fs.existsSync(file)) continue;

    let point = null;
    for (const line of fs.readFileSync(file, 'latin1').split(/\r?\n/)) {
      const [what, name, second, reason] = line.split('|');
      if (what === 'POINT') {
        if (!points.has(name)) points.set(name, {name, question: second, bins: new Map()});
        point = points.get(name);
      }
      if (what === 'BIN') {
        const bin = point.bins.get(name) || {name, hits: 0, reason};
        bin.hits += +second;
        point.bins.set(name, bin);
      }
    }
  }
  return [...points.values()].map(({name, question, bins}) => {
    const all      = [...bins.values()];
    const possible = all.filter(bin => !bin.reason);
    return {name, question, bins: all, possible: possible.length, covered: possible.filter(bin => bin.hits > 0).length};
  });
}

// =============================================================================
// 2. The page
// =============================================================================

const safe   = text => String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const number = value => value.toLocaleString('en-US');
const sum    = (list, key) => list.reduce((total, item) => total + item[key], 0);

const tile = (label, value, note = '') => `
    <div class="tile"><div class="label">${label}</div><div class="value">${value}</div><div class="note">${note}</div></div>`;

const testRow = test => `
      <tr>
        <td><span class="status ${test.passed ? 'good' : 'bad'}">${test.passed ? '&#10003; passed' : '&#10007; failed'}</span></td>
        <td>${safe(test.name)}</td>
        <td class="soft">${safe(test.test)}</td>
        <td class="n">${number(test.programs)}</td>
        <td class="n">${number(test.cycles)}</td>
        <td class="n">${number(test.instructions)}</td>
        <td class="n">${test.seconds} s</td>
        <td><a href="tests/${encodeURIComponent(test.name)}/vsim.log">log</a></td>
      </tr>`;

const failure = test => `
    <div class="failure">
      <h3>&#10007; ${safe(test.name)}</h3>
      <pre>${safe(details(test))}</pre>
      <p>Watch it in the browser: <code>node dv/run.js live ${safe(test.name)}</code></p>
    </div>`;

// The first complaint in the log, with the lines that belong to it
function details({log, errors}) {
  const lines = log.split(/\r?\n/).map(line => line.replace(/^# ?/, ''));
  const first = lines.findIndex(line => /UVM_(ERROR|FATAL) [^:]|\*\* (Error|Fatal)/.test(line));
  if (first < 0) return errors.join('\n') || 'The log has no result.';
  let last = first + 1;
  while (last < lines.length && /^ {4,}\S/.test(lines[last])) last++;
  return lines.slice(first, last).join('\n');
}

const binRow = bin => bin.reason
  ? `<li class="never" title="${safe(bin.reason)}"><span>&#8212;</span> ${safe(bin.name)} <small>${safe(bin.reason)}</small></li>`
  : bin.hits > 0
    ? `<li class="seen"><span>&#10003;</span> ${safe(bin.name)} <small>${number(bin.hits)}</small></li>`
    : `<li class="missing"><span>&#9675;</span> ${safe(bin.name)} <small>not seen</small></li>`;

const pointCard = point => {
  const percent = 100 * point.covered / Math.max(1, point.possible);
  return `
    <details class="point${point.covered < point.possible ? ' open-questions' : ''}">
      <summary>
        <div class="name">${safe(point.name)}</div>
        <div class="question">${safe(point.question)}</div>
        <div class="meter" role="img" aria-label="${point.covered} of ${point.possible} seen"><i style="width:${percent.toFixed(1)}%"></i></div>
        <div class="count">${point.covered} of ${point.possible}</div>
      </summary>
      <ul>${point.bins.map(binRow).join('')}</ul>
    </details>`;
};

function page({tests, simulator, seed, seconds, points, covered, possible}) {
  const failed = tests.filter(test => !test.passed);
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>RV-RT core: UVM report</title>
<style>
  :root { color-scheme: light; --page: #f6f6f5; --card: #ffffff; --text: #191919; --soft: #666666; --line: #e3e3e1;
          --bar: #257de0; --track: #dbe9fb; --good: #006c10; --bad: #c02a2b; --bad-back: #fdecec; }
  @media (prefers-color-scheme: dark) {
    :root { color-scheme: dark; --page: #101010; --card: #191919; --text: #efefef; --soft: #9c9c9c; --line: #2f2f2f;
            --bar: #338ced; --track: #1d3350; --good: #3fcf55; --bad: #ff8283; --bad-back: #331a1a; }
  }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--page); color: var(--text); font: 15px/1.5 system-ui, "Segoe UI", sans-serif; }
  main { max-width: 1080px; margin: 0 auto; padding: 28px 20px 60px; }
  h1 { font-size: 24px; margin: 0; } h2 { font-size: 18px; margin: 34px 0 12px; } h3 { font-size: 15px; margin: 0 0 6px; }
  .soft, .note, small { color: var(--soft); } a { color: var(--bar); }
  .tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin-top: 20px; }
  .tile, .point, .failure, .table { background: var(--card); border: 1px solid var(--line); border-radius: 10px; }
  .tile { padding: 14px 16px; } .label { color: var(--soft); font-size: 13px; } .value { font-size: 26px; font-weight: 600; } .note { font-size: 12.5px; }
  .table { overflow-x: auto; } table { border-collapse: collapse; width: 100%; }
  th, td { text-align: left; padding: 7px 12px; border-bottom: 1px solid var(--line); white-space: nowrap; }
  th { font-size: 13px; color: var(--soft); font-weight: 500; } tr:last-child td { border-bottom: 0; }
  .n { text-align: right; font-variant-numeric: tabular-nums; }
  .status { font-weight: 600; } .good { color: var(--good); } .bad { color: var(--bad); }
  .failure { padding: 14px 16px; margin-bottom: 12px; border-left: 4px solid var(--bad); }
  pre { margin: 0; padding: 10px 12px; background: var(--bad-back); border-radius: 6px; overflow-x: auto; font: 12.5px/1.5 Consolas, monospace; }
  code { font: 13px Consolas, monospace; } .failure p { margin: 8px 0 0; }
  .point { margin-bottom: 8px; } .point summary { display: grid; grid-template-columns: 210px 1fr 180px 80px; gap: 14px; align-items: center; padding: 10px 16px; cursor: pointer; list-style: none; }
  .point summary::-webkit-details-marker { display: none; } .name { font-weight: 600; } .question { color: var(--soft); font-size: 13.5px; }
  .meter { height: 8px; border-radius: 4px; background: var(--track); overflow: hidden; } .meter i { display: block; height: 100%; border-radius: 4px; background: var(--bar); }
  .count { text-align: right; font-variant-numeric: tabular-nums; }
  .point ul { margin: 0; padding: 4px 16px 14px; list-style: none; display: grid; grid-template-columns: repeat(auto-fill, minmax(290px, 1fr)); gap: 2px 18px; font-size: 13.5px; }
  .seen span { color: var(--good); } .missing { font-weight: 600; } .missing span { color: var(--bad); } .never { color: var(--soft); }
  .switch { display: flex; gap: 8px; align-items: center; margin-bottom: 10px; font-size: 14px; }
  body.only-missing .seen, body.only-missing .never, body.only-missing .point:not(.open-questions) { display: none; }
  @media (max-width: 760px) { .point summary { grid-template-columns: 1fr 70px; } .question { grid-column: 1 / -1; grid-row: 2; } .meter { grid-column: 1 / -1; grid-row: 3; } }
</style>
</head>
<body>
<main>
  <h1>RV-RT core: UVM report</h1>
  <div class="soft">${new Date().toLocaleString('en-GB')} &middot; ${safe(simulator)} &middot; seed ${safe(seed)} &middot; ${Math.floor(seconds / 60)} min ${seconds % 60} s</div>
  <div class="tiles">
${tile('Tests passed', `${tests.length - failed.length} of ${tests.length}`, failed.length ? 'see below what went wrong' : 'no difference between RTL and page')}
${tile('Programs', number(sum(tests, 'programs')))}
${tile('Clock cycles compared', number(sum(tests, 'cycles')), '136 signals in every cycle')}
${tile('Instructions compared', number(sum(tests, 'instructions')))}
${tile('Coverage', `${(100 * covered / Math.max(1, possible)).toFixed(1)} %`, `${covered} of ${possible} bins`)}
  </div>
${failed.length ? `  <h2>What went wrong</h2>${failed.map(failure).join('')}` : ''}
  <h2>Tests</h2>
  <div class="table"><table>
    <thead><tr><th>Result</th><th>Name</th><th>UVM test</th><th class="n">Programs</th><th class="n">Cycles</th><th class="n">Instructions</th><th class="n">Time</th><th></th></tr></thead>
    <tbody>${tests.map(testRow).join('')}
    </tbody>
  </table></div>
  <h2>Coverage</h2>
  <label class="switch"><input type="checkbox" id="missing"> show only what is missing</label>
${points.map(pointCard).join('')}
</main>
<script>
  const box = document.getElementById('missing');
  box.addEventListener('change', () => {
    document.body.classList.toggle('only-missing', box.checked);
    document.querySelectorAll('.open-questions').forEach(point => { point.open = box.checked; });
  });
</script>
</body>
</html>
`;
}

// =============================================================================
// 3. Write it
// =============================================================================

exports.writeReport = function (result) {
  const {OUT}    = require('./simulators.js');
  const points   = readCoverage(result.tests);
  const covered  = sum(points, 'covered');
  const possible = sum(points, 'possible');
  const file     = `${OUT}/report.html`;

  fs.writeFileSync(file, page({...result, points, covered, possible}));
  return {covered, possible, file, points};
};
