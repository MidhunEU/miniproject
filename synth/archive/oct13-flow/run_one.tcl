# run_one.tcl - full flow for ONE variant. Usage:
#   vivado -mode batch -source run_one.tcl -tclargs <USE_DSP 0|1> <block|distributed> <TAG>
# Run from synth/ (needs zeta_rom.hex in cwd for ROM init).
set USE_DSP  [lindex $argv 0]
set MEMSTYLE [lindex $argv 1]
set TAG      [lindex $argv 2]
set PART xc7z020clg400-1
set RDIR [file normalize "../model/vectors"]
file mkdir results
# copy ROM hex next to run dir (initial $readmemh("zeta_rom.hex"))
file copy -force [file join $RDIR zeta_rom.hex] ./zeta_rom.hex
read_verilog [list ../rtl/addmod.v ../rtl/submod.v ../rtl/barrett.v ../rtl/fqmul.v ../rtl/butterfly.v ../rtl/ntt_top.v]
read_xdc constraints.xdc
synth_design -top ntt_top -part $PART -generic USE_DSP=$USE_DSP -generic MEM_STYLE=\"$MEMSTYLE\"
opt_design
place_design
route_design
report_utilization -file results/util_${TAG}.txt
report_timing_summary -file results/timing_${TAG}.txt -max_paths 3
report_power -file results/power_vectorless_${TAG}.txt
puts "DONE ${TAG}: USE_DSP=${USE_DSP} MEM=${MEMSTYLE}"
