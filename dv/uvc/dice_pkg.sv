// -----------------------------------------------------------------------------
// File   : dice_pkg.sv
// Owner  : Eslam Ashraf
// Brief  : Random choices that also work in a simulator without a constraint solver
// -----------------------------------------------------------------------------
// Classes in this environment have normal "rand" fields and constraints. A full simulator
// solves them. The free ModelSim has no solver, so every such class also has a function
// throw_dice() that makes the same choice with the functions below.
//
// The macro RANDOMIZE in dice_macros.svh does the right thing in both cases.
// -----------------------------------------------------------------------------

package dice_pkg;

// True in "percent" of all cases
function automatic bit chance (input int percent);
 chance = ($urandom_range(99) < percent);
endfunction

// A number from low to high. $urandom_range alone can not make negative ones.
function automatic int between (input int low, input int high);
 between = low + int'($urandom_range(high - low));
endfunction

typedef string words_t [$];

// "a, b, c" -> a list with three words
function automatic words_t split(string text);
  words_t result;
  int     from = 0;

  for (int k = 0; k <= text.len(); k++)
   begin
    if ((k == text.len()) || (text[k] == ","))
     begin
      while ((from < k) && (text[from] == " ")) from++;
      if (k > from) result.push_back(text.substr(from, k - 1));
      from = k + 1;
     end
   end
  return result;
endfunction

// One word of a list like "add, sub, xor"
function automatic string one_of(string list);
  words_t words = split(list);
  return words[between(0, words.size() - 1)];
endfunction

endpackage
