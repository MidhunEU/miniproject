#!/bin/bash
# run_all.sh - build V1..V4 and refresh results.csv.
# Runnable from anywhere (cd's to this script's directory).
# V1=DSP+BRAM-ROM V2=LUT+BRAM-ROM V3=DSP+LUT-ROM V4=LUT+LUT-ROM
# (coeff reg-file is registers in all; MEM knob = zeta ROM placement)
set -e
cd "$(dirname "$0")"
# A fresh synthesis invalidates the previous activity-annotated power reports.
# Remove them so collect.py cannot mix old SAIF numbers with new area/timing;
# ./saif_power.sh regenerates them and refreshes results.csv.
rm -f results/V*/power_saif.rpt results/V*/V*.saif.gz
VIVADO=${VIVADO:-vivado}
run_one() {
  mkdir -p "results/$1"   # Vivado opens the log before the Tcl script creates the dir
  "$VIVADO" -mode batch -log "results/$1/vivado.log" -journal "results/$1/vivado.jou" -source synth_one.tcl -tclargs "$1" "$2" "$3"
}
run_one V1 1 1
run_one V2 0 1
run_one V3 1 0
run_one V4 0 0
python3 collect.py
echo "Area/timing/vectorless done. Run ./saif_power.sh to regenerate SAIF power."
