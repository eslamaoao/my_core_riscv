# -----------------------------------------------------------------------------
# File   : build.tcl
# Owner  : Eslam Ashraf
# Brief  : Synthesis, place and route of rv_rt_top with Vivado
# -----------------------------------------------------------------------------
# Start it from the top folder of the repository:
#
#   vivado -mode batch -source scripts/fpga/build.tcl
#   vivado -mode batch -source scripts/fpga/build.tcl -tclargs <part> <settings> ...
#
# Example with more pipeline registers, and another folder for the reports:
#   ... -tclargs xc7a100tcsg324-1 MUL_LAT 2 FPU_ADDMUL_LAT 5 OUT build/fpga_more
#
# It takes about 40 minutes. FLATTEN none keeps all module boundaries: this takes half of
# that, but the result is slower, because Vivado can not optimize across modules.
#
# rv_rt_top is a block inside a chip, so it is built "out of context": without pins.
# The reports are in build/fpga.
# -----------------------------------------------------------------------------

set part    [expr {$argc > 0 ? [lindex $argv 0] : "xc7a100tcsg324-1"}]
set out     build/fpga
set flatten rebuilt

# Settings are pairs: a name and a value. "NAME=2" also works. Windows often splits it
# into two words anyway.
set generics {}
foreach {name value} [split [string map {= " "} [join [lrange $argv 1 end]]]] {
  switch $name {
    OUT     { set out $value }
    FLATTEN { set flatten $value }
    default { lappend generics -generic $name=$value }
  }
}
file mkdir $out
set_param general.maxThreads 4

# The file list, without comments and empty lines
set list  [open rtl/rv_rt.f]
set files {}
foreach line [split [read $list] "\n"] {
  set line [string trim $line]
  if {$line ne "" && ![string match "//*" $line]} { lappend files $line }
}
close $list

read_verilog -sv $files
read_xdc constraints/rv_rt_top.xdc

eval synth_design -top rv_rt_top -part $part -mode out_of_context \
                  -flatten_hierarchy $flatten $generics
report_utilization    -file $out/area_synth.rpt -hierarchical -hierarchical_depth 4
report_timing_summary -file $out/timing_synth.rpt -max_paths 10
write_checkpoint -force $out/synth.dcp

if {[info exists ::env(SYNTH_ONLY)]} { exit 0 }

opt_design
place_design
phys_opt_design
route_design
report_utilization    -file $out/area.rpt -hierarchical -hierarchical_depth 4
report_timing_summary -file $out/timing.rpt -max_paths 10
report_timing         -file $out/paths.rpt -max_paths 40 -nworst 1 -unique_pins
write_checkpoint -force $out/routed.dcp

puts "worst slack: [get_property SLACK [get_timing_paths -max_paths 1]] ns"
