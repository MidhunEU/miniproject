#!/bin/bash
# saif_power.sh - SAIF-annotated power for V1..V4. Runnable from anywhere.
# Per variant: routed.dcp -> timesim netlist -> xvlog/xelab (NO SDF) -> xsim run with
# SAIF logging -> vivado read_saif + report_power -> results/<V>/power_saif.rpt (+ .saif.gz).
#
# Why no SDF: the testbench samples the readout port 25 ns after changing rd_addr. That
# port is a 256:1 combinational mux straight from an input pin to an output pin and is
# therefore unconstrained: report_timing -from rd_addr -to rd_data measures 30.6 ns at the
# slow corner (4.6 ns logic, 26.0 ns routing, slack infinite), i.e. the sampled value is
# still the PREVIOUS address's data. That is why SDF-annotated runs capture 9-67/256 wrong
# values: it is a real timing property of the unconstrained readout path, not simulator
# noise (see doc/readout_path.rpt). The clocked datapath itself closes timing normally and
# the unannotated gate-level run passes 256/256, so activity for power is taken from that
# passing run. A board wrapper must register rd_data before using it at 50 MHz.
#
# Knobs: SAIF_WORK=<scratch dir> (default /tmp/ntt_saif), VIVADO=<vivado binary>.
set -e
export LIBRARY_PATH=${LIBRARY_PATH:-/usr/lib/x86_64-linux-gnu}
ROOT=$(cd "$(dirname "$0")" && pwd)
WORK=${SAIF_WORK:-/tmp/ntt_saif}
VIVADO=${VIVADO:-vivado}
XIL_DIR=${XILINX_VIVADO:-}
if [ -z "$XIL_DIR" ]; then
  VB=$(command -v "$VIVADO" || true)
  [ -n "$VB" ] && XIL_DIR=$(cd "$(dirname "$(readlink -f "$VB")")/.." && pwd)
fi
GLBL=${GLBL:-$XIL_DIR/data/verilog/src/glbl.v}
if [ ! -f "$GLBL" ]; then echo "glbl.v not found at $GLBL (set GLBL or XILINX_VIVADO)"; exit 1; fi
TB=$ROOT/../tb/tb_ntt_top.v
HEX=$ROOT/../model/vectors

for V in V1 V2 V3 V4; do
  d=$WORK/${V,,}run
  mkdir -p "$d/sim"
  # 1) post-implementation netlist from the routed checkpoint
  cat > "$d/gen_netlist.tcl" <<EOF
open_checkpoint $ROOT/results/$V/routed.dcp
write_verilog -mode timesim -force $d/sim/ntt_top_timesim.v
write_sdf -force $d/sim/ntt_top_timesim.sdf
puts "GEN_DONE $V"
EOF
  $VIVADO -mode batch -notrace -source "$d/gen_netlist.tcl" -log "$d/gen.log" -journal "$d/gen.jou"
  # 2) compile + elaborate WITHOUT SDF
  ( cd "$d"
    xvlog -d NETLIST_SIM sim/ntt_top_timesim.v "$TB" "$GLBL" > xvlog.log 2>&1
    xelab tb_ntt_top glbl -s ntt_${V}_nosdf -debug typical \
      -L simprims_ver -L unisims_ver -L secureip -timescale 1ns/1ps --sdfnowarn > xelab.log 2>&1 )
  # 3) TB $readmemh files must sit in the xsim working dir (else 256/256 spurious fails)
  cp "$HEX/ntt_random_in.hex" "$HEX/ntt_random_exp.hex" "$HEX/zeta_rom.hex" "$d/"
  # SAIF window 0-19.5us: reset + 925 cycles (done ~19.25us). It deliberately
  # excludes the 6.4us rd_data readout sweep, so activity is the NTT itself.
  cat > "$d/cmds.tcl" <<EOF
open_saif $d/$V.saif
log_saif [get_objects -r /tb_ntt_top/dut/*]
run 19500ns
close_saif
run all
quit
EOF
  ( cd "$d" && xsim ntt_${V}_nosdf -t cmds.tcl > xsim_saif.log 2>&1 )
  grep -E "TB_RD_PORT|TB_NTT_TOP" "$d/xsim_saif.log"
  # Never annotate activity from a failing gate-level run.
  if ! grep -q "TB_NTT_TOP NETLIST PASS: 256/256 via port" "$d/xsim_saif.log"; then
    echo "SAIF SIM FAILED for $V; see $d/xsim_saif.log"; exit 1
  fi
  gzip -c "$d/$V.saif" > "$ROOT/results/$V/$V.saif.gz"
  # 4) annotate activity on the routed design + report power
  cat > "$d/power_saif.tcl" <<EOF
open_checkpoint $ROOT/results/$V/routed.dcp
read_saif -strip_path tb_ntt_top/dut $d/$V.saif
report_power -file $ROOT/results/$V/power_saif.rpt
puts "POWER DONE $V"
EOF
  $VIVADO -mode batch -notrace -source "$d/power_saif.tcl" -log "$d/power.log" -journal "$d/power.jou" | grep "POWER DONE"
done
python3 "$ROOT/collect.py"
echo "SAIF DONE"
