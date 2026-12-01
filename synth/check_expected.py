"""check_expected.py - is a freshly regenerated results.csv the same answer?

Placement and routing are seeded but not variance-controlled, so a re-run will
not reproduce the committed numbers to the last digit. This tool defines what
"same answer" means, so a teammate (or you, six months later) can tell a
tolerable drift from a broken build.

  PASS   within tolerance and identical to the rounding the baseline keeps
  DRIFT  within tolerance, small difference - expected on a re-run, not an error
  FAIL   outside tolerance, or a knob collapsed - stop and investigate

Tolerance is per metric, because the metrics fail differently: LUT/FF move by
whole percent with placement, while WNS is a routed delay and must be much
tighter, and DSP/BRAM are knob identity (V1/V3 must use DSPs, V3/V4 must not use
BRAM) so they must match exactly.

Run:  python3 synth/check_expected.py [--csv PATH] [--baseline PATH]
Run it after ./run_all.sh (area/timing/vectorless) and again after
./saif_power.sh (the SAIF columns fill in; the first run reports them SKIP).
Exit: 0 = no FAIL, 1 = at least one FAIL.
"""

import argparse
import csv
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# metric: (kind, tolerance) with kind in {rel, abs, exact}
TOL = {
    "LUT":        ("rel", 0.03),
    "FF":         ("rel", 0.03),
    "DSP":        ("exact", 0),
    "BRAM":       ("exact", 0),
    "WNS_ns":     ("abs", 0.30),
    "Fmax_MHz":   ("abs", 1.50),
    "T_us_925cyc": ("abs", 0.35),
    "P_vec_W":    ("abs", 0.010),
    "P_saif_W":   ("abs", 0.005),
    "E_A_uJ":     ("abs", 0.020),
    "E_saif_uJ":  ("abs", 0.020),
}
METRICS = ["LUT", "FF", "DSP", "BRAM", "WNS_ns", "Fmax_MHz", "T_us_925cyc",
           "P_vec_W", "E_A_uJ", "P_saif_W", "E_saif_uJ"]


def load(path):
    with open(path) as f:
        return {r["variant"]: r for r in csv.DictReader(f)}


def classify(metric, got, want):
    """Return (status, detail) for one cell."""
    if got == "" and want == "":
        return "SKIP", "no SAIF run yet"
    if got == "" or want == "":
        return "SKIP", "column empty on one side"
    g, w = float(got), float(want)
    kind, tol = TOL[metric]
    if kind == "exact":
        return ("PASS" if g == w else "FAIL"), "%.4g vs %.4g" % (g, w)
    if kind == "rel":
        limit = abs(w) * tol
    else:
        limit = tol
    delta = g - w
    if abs(delta) > limit:
        return "FAIL", "%.4g vs %.4g (delta %+.4g > %s %.4g)" % (g, w, delta, kind, limit)
    # identical after the CSV's own rounding?
    if abs(delta) < 10 ** -4 * max(1.0, abs(w)):
        return "PASS", "%.4g" % g
    return "DRIFT", "%.4g vs %.4g (delta %+.4g, within %s %.4g)" % (g, w, delta, kind, limit)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", default=os.path.join(HERE, "results", "results.csv"))
    ap.add_argument("--baseline", default=os.path.join(HERE, "expected_baseline.csv"))
    args = ap.parse_args()

    got = load(args.csv)
    want = load(args.baseline)
    counts = {"PASS": 0, "DRIFT": 0, "FAIL": 0, "SKIP": 0}
    fails = []
    drifts = []

    print("%-4s %-12s %10s %10s  %-5s %s" % ("var", "metric", "got", "baseline", "state", "detail"))
    for v in ["V1", "V2", "V3", "V4"]:
        for m in METRICS:
            status, detail = classify(m, got[v].get(m, ""), want[v].get(m, ""))
            counts[status] += 1
            if status in ("FAIL", "DRIFT"):
                print("%-4s %-12s %10s %10s  %-5s %s" % (v, m, got[v].get(m, ""), want[v].get(m, ""), status, detail))
            if status == "FAIL":
                fails.append("%s %s" % (v, m))
            elif status == "DRIFT":
                drifts.append("%s %s" % (v, m))

    total = sum(counts.values())
    print("\n%d cells: %d PASS, %d DRIFT, %d FAIL, %d SKIP"
          % (total, counts["PASS"], counts["DRIFT"], counts["FAIL"], counts["SKIP"]))
    if counts["SKIP"] and not counts["FAIL"]:
        print("SKIP usually means synth/expected_baseline.csv has SAIF columns empty "
              "or ./saif_power.sh has not run yet on the new build.")
    if drifts:
        print("DRIFT is expected on a fresh run (seeded but not variance-controlled placement); "
              "it is not a failure.")
    if fails:
        print("FAIL: outside tolerance or a knob collapsed:")
        for f in fails:
            print("  - " + f)
        print("Check, in this order: (1) did the knob defines/generics come out right in the log, "
              "(2) did synthesis warn about the RAM mapping, (3) only then suspect the RTL.")
        return 1
    print("CHECK PASS: this run is the same answer as the baseline.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
