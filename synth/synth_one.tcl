# synth_one.tcl - one variant: synth+place+route+reports (Level A vectorless power).
# usage: vivado -mode batch -source synth_one.tcl -tclargs <V1..V4> <USE_DSP 1/0> <ROM_BRAM 1/0>
# MEM knob = zeta ROM placement (coeff reg-file is registers in all variants, see rtl note).
# RAM_INIT always on: bakes coeff-RAM preload for netlist sim/board (zero area cost).
set variant [lindex $argv 0]
set use_dsp [lindex $argv 1]
set use_bram [lindex $argv 2]
set part xc7z020clg400-1
set root [file normalize [file dirname [info script]]]
cd $root
set rtl $root/../rtl
set outdir $root/results/$variant
file mkdir $outdir
# zeta ROM init file must be visible to synth for BRAM init
file copy -force $root/../model/vectors/zeta_rom.hex ./zeta_rom.hex
# coeff RAM preload (RAM_INIT define) - same vector the testbench pokes/drives
file copy -force $root/../model/vectors/ntt_random_in.hex ./ram_init.hex
read_verilog [glob $rtl/barrett.v $rtl/fqmul.v $rtl/butterfly.v $rtl/ntt_top.v]
read_xdc $root/ntt.xdc
set defines [list RAM_INIT]
if {$use_bram} { lappend defines ROM_BRAM }
if {[llength $defines] > 0} {
  synth_design -top ntt_top -part $part -generic [list USE_DSP=$use_dsp] -verilog_define $defines
} else {
  synth_design -top ntt_top -part $part -generic [list USE_DSP=$use_dsp]
}
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_timing_summary -file $outdir/timing.rpt -max_paths 3
report_power -file $outdir/power_vectorless.rpt
write_checkpoint -force $outdir/routed.dcp
puts "DONE $variant DSP=$use_dsp BRAM=$use_bram -> $outdir"
