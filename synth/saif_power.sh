#!/bin/bash
# saif_power.sh - SAIF-annotated power for V1..V4. Runnable from anywhere.
# Per variant: routed.dcp -> timesim netlist -> xvlog/xelab (NO SDF) -> xsim run with
# SAIF logging -> vivado read_saif + report_power -> results/<V>/power_saif.rpt (+ .saif.gz).
#
# SAIF_WINDOW_NS=<ns> controls the activity window (default 19500: reset + one NTT
# plus the first ~9 readout cycles). The script fails if the trace ends before
# `done`, and also if the window runs more than SAIF_TAIL_NS (default 300) past it,
# which would fold the 256-address readout sweep into "NTT power".
#
# Why no SDF: the testbench samples the readout port 25 ns after changing rd_addr. That
# port is a 256:1 combinational mux straight from an input pin to an output pin and is
# therefore unconstrained: report_timing -from rd_addr -to rd_data measures 29.3 ns at the
# slow corner (4.9 ns logic, 24.4 ns routing, slack infinite), i.e. the sampled value is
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
  # SAIF window: reset + the transform, and whatever is left of the window after
  # `done` - about 9 of the 256 readout addresses (~0.25 us of a ~6.4 us sweep).
  # The window is checked from both sides: a longer RTL fails instead of silently
  # powering a truncated trace, and a window that runs far past `done` would fold
  # the readout sweep into the number.
  WINDOW_NS=${SAIF_WINDOW_NS:-19500}
  TAIL_NS=${SAIF_TAIL_NS:-300}
  cat > "$d/cmds.tcl" <<EOF
open_saif $d/$V.saif
log_saif [get_objects -r /tb_ntt_top/dut/*]
run ${WINDOW_NS}ns
close_saif
run all
quit
EOF
  if ! ( cd "$d" && xsim ntt_${V}_nosdf -t cmds.tcl > xsim_saif.log 2>&1 ); then
    echo "SAIF SIM ERRORED for $V; see $d/xsim_saif.log"; exit 1
  fi
  grep -E "TB_RD_PORT|TB_NTT_TOP" "$d/xsim_saif.log" || true
  # Never annotate activity from a failing gate-level run.
  if ! grep -q "TB_NTT_TOP NETLIST PASS: 256/256 via port" "$d/xsim_saif.log"; then
    echo "SAIF SIM FAILED for $V; see $d/xsim_saif.log"; exit 1
  fi
  done_ps=$(sed -n 's/.*NTT fwd done at \([0-9][0-9]*\).*/\1/p' "$d/xsim_saif.log" | head -1)
  if [ -z "$done_ps" ]; then
    echo "SAIF SIM: no 'NTT fwd done at' line for $V (window closed before done?); see $d/xsim_saif.log"; exit 1
  fi
  if [ "$done_ps" -ge $((WINDOW_NS * 1000)) ]; then
    echo "SAIF WINDOW TOO SHORT for $V: done at ${done_ps}ps, window ${WINDOW_NS}ns - raise SAIF_WINDOW_NS"
    exit 1
  fi
  tail_ns=$(( (WINDOW_NS * 1000 - done_ps) / 1000 ))
  if [ "$tail_ns" -gt "$TAIL_NS" ]; then
    echo "SAIF WINDOW RUNS PAST done for $V: done at ${done_ps}ps, window ${WINDOW_NS}ns (${tail_ns}ns of readout inside it)"
    echo "  that folds the readout sweep into the reported NTT power; lower SAIF_WINDOW_NS or raise SAIF_TAIL_NS deliberately"
    exit 1
  fi
  echo "SAIF window ok for $V: done at ${done_ps}ps, ${tail_ns}ns of trailing readout inside ${WINDOW_NS}ns"
  gzip -c "$d/$V.saif" > "$ROOT/results/$V/$V.saif.gz"
  # 4) annotate activity on the routed design + report power
  cat > "$d/power_saif.tcl" <<EOF
open_checkpoint $ROOT/results/$V/routed.dcp
read_saif -strip_path tb_ntt_top/dut $d/$V.saif
report_power -file $ROOT/results/$V/power_saif.rpt
puts "POWER DONE $V"
EOF
  if ! $VIVADO -mode batch -notrace -source "$d/power_saif.tcl" -log "$d/power.log" -journal "$d/power.jou" | grep "POWER DONE"; then
    echo "POWER REPORT FAILED for $V; see $d/power.log"; exit 1
  fi
  # read_saif silently falls back to default activity if the hierarchy does not
  # match. Vivado 2026.1 says "WARNING: [Power 33-395] Could not find -strip_path
  # argument ... in net(s)." - and for an input it cannot read at all (a .saif.gz,
  # for instance) it says nothing. If the annotation missed, the report is
  # vectorless wearing a SAIF name, so warn on the known message and then check the
  # result positively: SAIF and vectorless power must not agree.
  if grep -qiE "WARNING.*(no matching|not found|could not find|could not be applied)" "$d/power.log"; then
    echo "SAIF ANNOTATION DID NOT MATCH for $V; see $d/power.log"; exit 1
  fi
  python3 - "$ROOT/results/$V/power_saif.rpt" "$ROOT/results/$V/power_vectorless.rpt" "$V" <<'PY'
import re, sys

def summary(path):
    s = open(path).read()
    t = re.search(r"Total On-Chip Power \(W\)\s*\|\s*([0-9.]+)", s)
    d = re.search(r"Dynamic \(W\)\s*\|\s*([0-9.]+)", s)
    if not (t and d):
        sys.exit("SAIF CHECK: cannot parse %s" % path)
    return float(t.group(1)), float(d.group(1))

try:
    ts, ds = summary(sys.argv[1])
    tv, dv = summary(sys.argv[2])
except FileNotFoundError as e:
    sys.exit("SAIF CHECK: %s is missing - run ./run_all.sh first" % e.filename)
if abs(ts - tv) < 0.002 and abs(ds - dv) < 0.002:
    sys.exit("SAIF ANNOTATION PRODUCED VECTORLESS ACTIVITY for %s: %.3f W / %.3f W dynamic, "
             "identical to power_vectorless.rpt" % (sys.argv[3], ts, ds))
print("SAIF check ok for %s: %.3f W (vectorless %.3f W)" % (sys.argv[3], ts, tv))
PY
done
python3 "$ROOT/collect.py"
echo "SAIF DONE"
