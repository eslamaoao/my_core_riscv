// -----------------------------------------------------------------------------
// File   : cover_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Functional coverage that works in every simulator
// -----------------------------------------------------------------------------
// The usual way is a covergroup. The free ModelSim can not load one, so these small classes do
// the same. A cover point is a question about the tests. Its bins are the possible answers, and
// it counts how often each of them was seen:
//
//   point = plan.point("Exceptions", "Which exceptions happened, and in which mode?");
//   point.pairs("illegal instruction, breakpoint", "user mode, machine mode");
//   ...
//   point.hit2("breakpoint", "user mode");
//
// A bin that can not happen in this core is taken out with never(). The reason is in the report,
// so everybody can check it.
// -----------------------------------------------------------------------------

`include "uvm_macros.svh"

package cover_pkg;

import uvm_pkg::*;
import dice_pkg::*;

// =============================================================================
// One question
// =============================================================================

class cover_point;
  string  name;
  string  question;
  words_t names;                       // of the bins, in the order of the report
  int     hits [string];
  string  why  [string];               // bins that can not happen, and the reason

  function new(string name, string question);
    this.name     = name;
    this.question = question;
  endfunction

  function void add(string list);
    words_t words = split(list);

    foreach (words[k])
     begin
      names.push_back(words[k]);
      hits[words[k]] = 0;
     end
  endfunction

  // Every word of the first list together with every word of the second one
  function void pairs(string rows, string columns);
    words_t a = split(rows);
    words_t b = split(columns);

    foreach (a[i]) foreach (b[k]) add_one({a[i], " / ", b[k]});
  endfunction

  function void add_one(string bin);
    names.push_back(bin);
    hits[bin] = 0;
  endfunction

  function void never(string bin, string reason);
    if (!hits.exists(bin)) `uvm_fatal("COVERAGE", {name, " has no bin ", bin})
    why[bin] = reason;
  endfunction

  function void hit(string bin);
    if (!hits.exists(bin)) `uvm_error("COVERAGE", {name, " has no bin ", bin})
    else                   hits[bin]++;
  endfunction

  function void hit2(string row, string column);
    hit({row, " / ", column});
  endfunction

  function int covered();
    covered = 0;
    foreach (names[k]) if (!why.exists(names[k]) && (hits[names[k]] > 0)) covered++;
  endfunction

  function int possible();
    possible = names.size() - why.num();
  endfunction
endclass

// =============================================================================
// All questions together
// =============================================================================

class cover_plan;
  cover_point points [$];

  function cover_point point(string name, string question);
    point = new(name, question);
    points.push_back(point);
  endfunction

  // dv/run.js puts the files of all tests together and makes the report.
  function void save(string file);
    int f = $fopen(file, "w");

    if (f == 0) `uvm_fatal("COVERAGE", {"cannot write ", file})
    foreach (points[p])
     begin
      cover_point x = points[p];
      $fdisplay(f, "POINT|%s|%s", x.name, x.question);
      foreach (x.names[k])
       begin
        string bin = x.names[k];
        $fdisplay(f, "BIN|%s|%0d|%s", bin, x.hits[bin], x.why.exists(bin) ? x.why[bin] : "");
       end
     end
    $fclose(f);
  endfunction

  function string summary();
    int covered  = 0;
    int possible = 0;

    foreach (points[p])
     begin
      covered  += points[p].covered();
      possible += points[p].possible();
     end
    summary = $sformatf("%0d of %0d bins, %0d questions", covered, possible, points.size());
  endfunction
endclass

endpackage
