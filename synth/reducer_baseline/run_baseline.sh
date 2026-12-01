#!/bin/bash
# run_baseline.sh - rebuild the divider ('%') baseline against the CURRENT RTL.
#
# Why this exists: the original baseline was measured before the shared-butterfly
# refactor and the wr_en load port, so subtracting it from the current results
# mixed two different RTL revisions. This rebuilds the baseline from the present
# rtl/ with only barrett.v swapped, so the pair differs in the reducer alone.
#
# It copies the tree to a scratch directory (default /tmp/ntt_reducer_baseline)
# and runs the whole flow there. The checked-in synth/results/ is never touched,
# so the two sets of numbers cannot be confused.
#
# usage: ./run_baseline.sh            (Vivado must be on PATH)
#        BASE_WORK=/path ./run_baseline.sh
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=${BASE_WORK:-/tmp/ntt_reducer_baseline}
export LIBRARY_PATH=${LIBRARY_PATH:-/usr/lib/x86_64-linux-gnu}

rm -rf "$WORK"
mkdir -p "$WORK/synth"
cp -a "$ROOT/rtl" "$ROOT/tb" "$ROOT/model" "$WORK"/
cp -a "$ROOT/synth/synth_one.tcl" "$ROOT/synth/run_all.sh" \
      "$ROOT/synth/saif_power.sh" "$ROOT/synth/collect.py" \
      "$ROOT/synth/ntt.xdc" "$WORK/synth/"
chmod +x "$WORK/synth/run_all.sh" "$WORK/synth/saif_power.sh"
# The only difference from the checked-in design: `%` instead of shift-add Barrett.
cp "$HERE/barrett_percent.v" "$WORK/rtl/barrett.v"
echo "scratch tree: $WORK (rtl/barrett.v replaced with the % reducer)"

cd "$WORK/synth"
./run_all.sh
SAIF_WORK="$WORK/saif" ./saif_power.sh

for V in V1 V2 V3 V4; do
    mkdir -p "$HERE/$V"
    cp "results/$V/util.rpt" "results/$V/timing.rpt" \
       "results/$V/power_vectorless.rpt" "results/$V/power_saif.rpt" "$HERE/$V/"
done
cp results/results.csv "$HERE/results.csv"

# Provenance: a hash of the RTL this baseline was built from, comments stripped
# so that comment-only edits do not invalidate it. tools/audit.py recomputes the
# same hash over the current rtl/ and fails if the two ever describe different
# logic - that is what stops this table from silently drifting away from the
# results it is compared against.
python3 - "$WORK/rtl" "$HERE/PROVENANCE.txt" <<'PY'
import hashlib, os, re, sys
rtl, out = sys.argv[1], sys.argv[2]
names = ["butterfly.v", "fqmul.v", "ntt_top.v"]   # barrett.v is the swapped file
h = hashlib.sha256()
for n in names:
    src = open(os.path.join(rtl, n)).read()
    src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    src = re.sub(r"//[^\n]*", "", src)
    h.update(re.sub(r"\s+", " ", src).strip().encode())
with open(out, "w") as f:
    f.write("RTL_NORMALIZED_SHA256 " + h.hexdigest() + "\n")
    f.write("files " + " ".join(names) + "\n")
    f.write("reducer rtl/barrett.v replaced by reducer_baseline/barrett_percent.v\n")
print("provenance -> " + out)
PY
echo "BASELINE DONE -> $HERE (scratch kept at $WORK; delete it when done)"
