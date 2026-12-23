# -----------------------------------------------------------------------------
# File   : run.do
# Owner  : Eslam Ashraf
# Brief  : Compiles the ID stage and runs all its tests, in ModelSim or Questa
# -----------------------------------------------------------------------------
# Start it from the top folder of the repository:
#
#   vsim -c -do tb/id/run.do                 all tests, about 1 minute
#   vsim -c -do "do tb/id/run.do full"       also all instruction words, 10 minutes
#   vsim -c -do "do tb/id/run.do my.s"       only your own program
#
# The golden model is the HTML explorers. Node.js (nodejs.org) runs them here
# without a browser. To check your own program, write it in the core explorer
# ("Your turn"), copy the text into a file and give the name of that file.
#
# The last line says PASSED or FAILED. All files that it makes are in build/id:
# one log per test, the compiled design and the golden results.
# -----------------------------------------------------------------------------

onbreak {resume}
onerror {quit -f -code 1}

quietly set out    build/id
quietly set failed {}
quietly set what   quick
if {$argc > 0} { quietly set what $1 }
file mkdir $out

# Runs one test. A test passes only if it reaches its last line, "... PASSED".
proc run_test {name top args} {
  global out failed
  transcript file $out/$name.log
  eval vsim -quiet -onfinish stop -wlf $out/$name.wlf -lib $out/work $top $args
  onbreak {resume}
  run -all
  quit -sim
  transcript file $out/run.log

  set log [open $out/$name.log]
  if {![string match "*: PASSED*" [read $log]]} { lappend failed $name }
  close $log
}

# Runs the HTML explorers, then compares the RTL with them in every clock cycle
proc run_golden {args} {
  global out failed
  if {[catch {eval exec node tb/id/golden.js $out/golden.txt $args} message]} {
    lappend failed golden_model
  }
  echo $message
  run_test golden tb_id_golden
}

# -----------------------------------------------------------------------------
# 1. Compile: first the design, then the tests
# -----------------------------------------------------------------------------

transcript file $out/run.log
file delete transcript
if {![file exists $out/work]} { vlib $out/work }

vlog -sv -quiet -work $out/work -f rtl/id/id_stage.f
vlog -sv -quiet -work $out/work tb/id/riscv_opcodes_pkg.sv tb/id/id_ref_pkg.sv tb/id/id_stage_sva.sv
vlog -sv -quiet -work $out/work tb/id/tb_id_golden.sv tb/id/tb_id_stage.sv tb/id/tb_id_decoder.sv

# -----------------------------------------------------------------------------
# 2. Run
# -----------------------------------------------------------------------------

if {[string match "*.s" $what]} {
  run_golden $what

} else {
  run_golden

  # The complete stage: directed tests, then random programs. Every seed gives
  # different programs.
  foreach seed {1 2 3} {
    run_test stage_seed$seed tb_id_stage -sv_seed $seed +cycles=40000
  }

  # The decoder: all instruction words, or 1 of every 63
  if {$what == "full"} {
    run_test decoder_full  tb_id_decoder
  } else {
    run_test decoder_quick tb_id_decoder +slice=5 +slices=63
  }
}

# -----------------------------------------------------------------------------
# 3. Result
# -----------------------------------------------------------------------------

if {[llength $failed] == 0} {
  echo "ID stage: ALL TESTS PASSED"
} else {
  echo "ID stage: FAILED: $failed"
}
if {[batch_mode]} { quit -f -code [llength $failed] }
