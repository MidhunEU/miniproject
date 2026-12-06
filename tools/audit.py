"""audit.py - the repo's own truth check.

Re-derives every number this project publishes, from the raw Vivado reports,
and compares them against the CSV files and the prose. Nothing here trusts a
hand-typed value: if a report, the CSV and the README disagree, this exits 1.

Run:  python3 tools/audit.py          (from anywhere; paths are repo-relative)
Exit: 0 = every claim verified, 1 = at least one mismatch (each is printed).

Sections
  reports   - util/timing/power reports parse and agree with results.csv
  derived   - Fmax, T, E recomputed from WNS/P/cycles rather than read back
  prose     - the numbers and ranges quoted in README.md / REPRODUCE.txt
  structure - testbench and vector counts, RTL constants, cycle arithmetic
  spec      - design.md "Spec deltas" against doc/spec.pdf (if pdftotext exists)

A claim added to the README without a check here is an unverified claim; add
it to this file in the same change.
"""

import csv
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "synth", "results")
BASE = os.path.join(ROOT, "synth", "reducer_baseline")
PERIOD_NS = 20.0          # 50 MHz constraint in synth/ntt.xdc
CYCLES = 925              # forward NTT, measured by tb_ntt_top
VARIANTS = ["V1", "V2", "V3", "V4"]

fails = []
notes = []


def check(name, ok, detail=""):
    print(("  PASS  " if ok else "  FAIL  ") + name + ("" if ok else "  <- " + detail))
    if not ok:
        fails.append(name + ("  [" + detail + "]" if detail else ""))


def close(a, b, tol):
    return a is not None and b is not None and abs(a - b) <= tol


def read(path):
    with open(path) as f:
        return f.read()


def deadline(text, kind):
    """Strip // and /* */ comments so code checks cannot match prose."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return text


# ---------------------------------------------------------------- reports ----
def parse_util(v):
    txt = read(os.path.join(RES, v, "util.rpt"))

    def row(name):
        # | Site Type | Used | Fixed | Prohibited | Available | Util% |
        m = re.search(r"\|\s*" + name + r"\s*\|\s*([0-9.]+)\s*\|\s*[-0-9.]+\s*\|\s*[-0-9.]+\s*\|\s*([0-9]+)", txt)
        if not m:
            raise SystemExit("PARSE FAIL: %s row in %s/util.rpt" % (name, v))
        return float(m.group(1)), int(m.group(2))

    lut, lut_av = row("Slice LUTs")
    ff, _ = row("Slice Registers")
    dsp, dsp_av = row("DSPs")
    bram, bram_av = row("Block RAM Tile")
    # "LUT as Memory" is LUTRAM; a read-only ROM shows up here only if Vivado
    # really inferred distributed RAM. RAMB18 tells us the BRAM side is one tile.
    lut_mem = 0
    m = re.search(r"\|\s*LUT as Memory\s*\|\s*([0-9.]+)", txt)
    if m:
        lut_mem = int(float(m.group(1)))
    ramb18 = 0
    m = re.search(r"\|\s*RAMB18\s*\|\s*([0-9.]+)", txt)
    if m:
        ramb18 = int(float(m.group(1)))
    return dict(
        LUT=int(lut), FF=int(ff), DSP=int(dsp), BRAM=bram,
        LUT_mem=lut_mem, RAMB18=ramb18,
        LUT_avail=lut_av, DSP_avail=dsp_av, BRAM_avail=bram_av,
        state=(re.search(r"Design State\s*:\s*(\w+)", txt) or [None, "?"])[1],
        device=(re.search(r"Device\s*:\s*([\w-]+)", txt) or [None, "?"])[1],
    )


def parse_timing(v):
    txt = read(os.path.join(RES, v, "timing.rpt"))
    per_clock = re.search(r"^clk\s+(-?\d+\.\d+)", txt, re.M)
    if not per_clock:
        raise SystemExit("PARSE FAIL: clk WNS row in %s/timing.rpt" % v)
    wns = float(per_clock.group(1))
    summary = re.search(r"WNS\(ns\).*?\n\s*-+\n\s*(-?\d+\.\d+)", txt)
    if summary:
        check("%s timing summary WNS agrees with the per-clock row" % v,
              close(wns, float(summary.group(1)), 0.0015),
              "clk=%s summary=%s" % (wns, summary.group(1)))
    check("%s timing report states all constraints are met" % v,
          "All user specified timing constraints are met" in txt, "")
    return wns


def parse_power(path):
    txt = read(path)

    def get(label):
        m = re.search(re.escape(label) + r"\s*\|\s*([\d.]+)", txt)
        return float(m.group(1)) if m else None

    return dict(total=get("Total On-Chip Power (W)"),
                dynamic=get("Dynamic (W)"),
                static=get("Device Static (W)"))


def load_csv(path):
    with open(path) as f:
        return {r["variant"]: r for r in csv.DictReader(f)}


# ----------------------------------------------------------------- reports ---
print("== reports: parse each variant, cross-check results.csv ==")
util = {v: parse_util(v) for v in VARIANTS}
wns = {v: parse_timing(v) for v in VARIANTS}
pvec = {v: parse_power(os.path.join(RES, v, "power_vectorless.rpt")) for v in VARIANTS}
psaif = {v: parse_power(os.path.join(RES, v, "power_saif.rpt")) for v in VARIANTS}
csvr = load_csv(os.path.join(RES, "results.csv"))

for v in VARIANTS:
    r = csvr[v]
    check("%s report is post-route" % v, util[v]["state"].lower() == "routed", util[v]["state"])
    check("%s report is for xc7z020clg400-1" % v, util[v]["device"] == "xc7z020clg400-1", util[v]["device"])
    check("%s results.csv LUT == util report" % v, int(r["LUT"]) == util[v]["LUT"],
          "csv=%s rpt=%s" % (r["LUT"], util[v]["LUT"]))
    check("%s results.csv FF == util report" % v, int(r["FF"]) == util[v]["FF"],
          "csv=%s rpt=%s" % (r["FF"], util[v]["FF"]))
    check("%s results.csv DSP == util report" % v, int(r["DSP"]) == util[v]["DSP"],
          "csv=%s rpt=%s" % (r["DSP"], util[v]["DSP"]))
    check("%s results.csv BRAM == util report" % v, close(float(r["BRAM"]), util[v]["BRAM"], 0.001),
          "csv=%s rpt=%s" % (r["BRAM"], util[v]["BRAM"]))
    check("%s results.csv WNS == timing report" % v, close(float(r["WNS_ns"]), wns[v], 0.0015),
          "csv=%s rpt=%s" % (r["WNS_ns"], wns[v]))
    check("%s results.csv P_vec == vectorless report" % v,
          close(float(r["P_vec_W"]), pvec[v]["total"], 0.0006),
          "csv=%s rpt=%s" % (r["P_vec_W"], pvec[v]["total"]))
    check("%s results.csv P_saif == SAIF report" % v,
          close(float(r["P_saif_W"]), psaif[v]["total"], 0.0006),
          "csv=%s rpt=%s" % (r["P_saif_W"], psaif[v]["total"]))
    check("%s SAIF dynamic + static == total" % v,
          close(psaif[v]["dynamic"] + psaif[v]["static"], psaif[v]["total"], 0.0015),
          "%s + %s != %s" % (psaif[v]["dynamic"], psaif[v]["static"], psaif[v]["total"]))
    check("%s vectorless dynamic + static == total" % v,
          close(pvec[v]["dynamic"] + pvec[v]["static"], pvec[v]["total"], 0.0015),
          "%s + %s != %s" % (pvec[v]["dynamic"], pvec[v]["static"], pvec[v]["total"]))

# The memory knob is documented as "RAMB18 vs LUT logic", so the reports must
# show exactly that: one RAMB18 and no LUTRAM on the BRAM side, no RAM at all on
# the other. If Vivado ever starts inferring LUTRAM, the docs' wording is wrong
# and this fires.
for v in VARIANTS:
    if v in ("V1", "V2"):
        check("%s uses exactly one RAMB18 for the zeta ROM" % v,
              util[v]["RAMB18"] == 1 and util[v]["BRAM"] == 0.5,
              "RAMB18=%s BRAM=%s" % (util[v]["RAMB18"], util[v]["BRAM"]))
    else:
        check("%s uses no block RAM" % v, util[v]["BRAM"] == 0 and util[v]["RAMB18"] == 0,
              "BRAM=%s RAMB18=%s" % (util[v]["BRAM"], util[v]["RAMB18"]))
for v in VARIANTS:
    check("%s ROM is not LUTRAM (LUT as Memory = 0)" % v, util[v]["LUT_mem"] == 0,
          "LUT as Memory=%s" % util[v]["LUT_mem"])
print("\n== derived: Fmax / T / E recomputed from the reports ==")
derived = {}
for v in VARIANTS:
    fmax = 1000.0 / (PERIOD_NS - wns[v])
    t_us = CYCLES / fmax
    derived[v] = dict(Fmax=fmax, T=t_us,
                      E_A=pvec[v]["total"] * t_us,
                      E_saif=psaif[v]["total"] * t_us)
    r = csvr[v]
    check("%s results.csv Fmax == 1000/(20-WNS)" % v, close(float(r["Fmax_MHz"]), fmax, 0.06),
          "csv=%s calc=%.3f" % (r["Fmax_MHz"], fmax))
    check("%s results.csv T == 925/Fmax" % v, close(float(r["T_us_925cyc"]), t_us, 0.0012),
          "csv=%s calc=%.4f" % (r["T_us_925cyc"], t_us))
    check("%s results.csv E_A == P_vec*T" % v, close(float(r["E_A_uJ"]), derived[v]["E_A"], 0.0006),
          "csv=%s calc=%.4f" % (r["E_A_uJ"], derived[v]["E_A"]))
    check("%s results.csv E_saif == P_saif*T" % v, close(float(r["E_saif_uJ"]), derived[v]["E_saif"], 0.0006),
          "csv=%s calc=%.4f" % (r["E_saif_uJ"], derived[v]["E_saif"]))

# ---------------------------------------------------------------- prose ------
print("\n== prose: README and REPRODUCE state what the reports say ==")
readme = read(os.path.join(ROOT, "README.md"))
reproduce = read(os.path.join(ROOT, "REPRODUCE.txt"))
design = read(os.path.join(ROOT, "doc", "design.md"))

RESULTS_ROW = (r"\|\s*" + "{v}" + r"\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|"
               r"\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|")
for v in VARIANTS:
    m = re.search(RESULTS_ROW.format(v=v), readme)
    if not m:
        check("README Results table has a row for %s" % v, False, "row not found")
        continue
    got = m.groups()
    r = csvr[v]
    exp = (r["LUT"], r["FF"], r["DSP"], r["BRAM"], r["Fmax_MHz"],
           r["T_us_925cyc"], r["P_vec_W"], r["P_saif_W"], r["E_saif_uJ"])
    ok = (got[0] == exp[0] and got[1] == exp[1] and got[2] == exp[2]
          and close(float(got[3]), float(exp[3]), 0.001)
          and all(close(float(a), float(b), 0.0006) for a, b in zip(got[4:], exp[4:])))
    check("README Results row %s matches results.csv" % v, ok, "doc=%s csv=%s" % (got, exp))

for v in VARIANTS:
    r = csvr[v]
    line = ",".join([v, r["LUT"], r["FF"], r["DSP"], r["BRAM"], r["WNS_ns"],
                     r["Fmax_MHz"], r["T_us_925cyc"], r["P_vec_W"], r["E_A_uJ"],
                     r["P_saif_W"], r["E_saif_uJ"]])
    check("REPRODUCE expected CSV line for %s matches results.csv" % v, line in reproduce,
          "missing: " + line)

# Same-revision check: the divider baseline must have been built from the same
# RTL that produced results.csv. The hash ignores comments (so comment edits do
# not invalidate it) and covers everything else.
import hashlib


def rtl_norm_hash(names):
    h = hashlib.sha256()
    for n in names:
        src = read(os.path.join(ROOT, "rtl", n))
        src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
        src = re.sub(r"//[^\n]*", "", src)
        h.update(re.sub(r"\s+", " ", src).strip().encode())
    return h.hexdigest()


prov_path = os.path.join(BASE, "PROVENANCE.txt")
if os.path.exists(prov_path):
    prov = read(prov_path)
    m = re.search(r"RTL_NORMALIZED_SHA256\s+([0-9a-f]{64})", prov)
    files = (re.search(r"files\s+(.*)", prov) or [None, "butterfly.v fqmul.v ntt_top.v"])[1].split()
    check("divider baseline records the RTL it was built from", m is not None, "no hash in PROVENANCE.txt")
    if m:
        check("divider baseline was built from the same RTL as results.csv",
              m.group(1) == rtl_norm_hash(files),
              "baseline hash differs from current rtl/ - re-run reducer_baseline/run_baseline.sh")
else:
    notes.append("reducer baseline provenance missing; run reducer_baseline/run_baseline.sh")

base_csv = load_csv(os.path.join(BASE, "results.csv"))
for v in VARIANTS:
    b = base_csv[v]
    m = re.search(r"\|\s*" + v + r"\s+divider\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|"
                  r"\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|", readme)
    if not m:
        check("README reducer table has a divider row for %s" % v, False, "row not found")
        continue
    got = m.groups()
    ok = (got[0] == b["LUT"] and got[1] == b["DSP"]
          and close(float(got[2]), float(b["Fmax_MHz"]), 0.001)
          and close(float(got[3]), float(b["P_saif_W"]), 0.0006)
          and close(float(got[4]), float(b["E_saif_uJ"]), 0.0006))
    check("README reducer divider row %s matches reducer_baseline/results.csv" % v, ok,
          "doc=%s baseline=%s" % (got, [b["LUT"], b["DSP"], b["Fmax_MHz"], b["P_saif_W"], b["E_saif_uJ"]]))
    # ... and the Barrett side of the same table is results.csv, so check it too.
    m = re.search(r"\|\s*" + v + r"\s+Barrett\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|"
                  r"\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|", readme)
    if not m:
        check("README reducer table has a Barrett row for %s" % v, False, "row not found")
        continue
    got = m.groups()
    r = csvr[v]
    ok = (got[0] == r["LUT"] and got[1] == r["DSP"]
          and close(float(got[2]), float(r["Fmax_MHz"]), 0.001)
          and close(float(got[3]), float(r["P_saif_W"]), 0.0006)
          and close(float(got[4]), float(r["E_saif_uJ"]), 0.0006))
    check("README reducer Barrett row %s matches results.csv" % v, ok,
          "doc=%s csv=%s" % (got, [r["LUT"], r["DSP"], r["Fmax_MHz"], r["P_saif_W"], r["E_saif_uJ"]]))

# ranges and ratios quoted in the readings
lut_max = max(util[v]["LUT"] for v in VARIANTS)
lut_av = util["V1"]["LUT_avail"]
util_pct = int(round(100.0 * lut_max / lut_av))
check("README utilization (%d%%-utilized) matches the reports" % util_pct,
      "%d%%-utilized" % util_pct in readme, "computed %d%% from %d/%d LUTs" % (util_pct, lut_max, lut_av))

dsp_used = max(util[v]["DSP"] for v in VARIANTS)
bram_used = max(util[v]["BRAM"] for v in VARIANTS)
check("README DSP budget claim matches", "%d of %d" % (dsp_used, util["V1"]["DSP_avail"]) in readme,
      "computed %d of %d" % (dsp_used, util["V1"]["DSP_avail"]))
check("README BRAM budget claim matches", "%s of %d" % (bram_used, util["V1"]["BRAM_avail"]) in readme,
      "computed %s of %d" % (bram_used, util["V1"]["BRAM_avail"]))

pmin = min(psaif[v]["total"] for v in VARIANTS)
pmax = max(psaif[v]["total"] for v in VARIANTS)
spread = int(round(100.0 * (pmax - pmin) / pmin))
check("README SAIF spread (%d%%) matches" % spread, "%d%% spread" % spread in readme,
      "computed %.4f..%.4f W -> %d%%" % (pmin, pmax, spread))
check("README SAIF range matches", "%.3f-%.3f W" % (pmin, pmax) in readme,
      "computed %.3f-%.3f W" % (pmin, pmax))

# The reports carry 3 decimals, so milliwatts are the real precision; dividing the
# floats directly gives 20.499999999999996 for the 20.5 % case. Rounded half up,
# the published range is 21-29 %.
def over_pct(v):
    ts = int(round(psaif[v]["total"] * 1000))
    tv = int(round(pvec[v]["total"] * 1000))
    return 100.0 * (tv - ts) / ts
ratios = [over_pct(v) for v in VARIANTS]
lo, hi = int(min(ratios) + 0.5), int(max(ratios) + 0.5)
check("README vectorless over-estimate (%d-%d%%) matches" % (lo, hi), "%d-%d%%" % (lo, hi) in readme,
      "computed %d-%d%% (%.2f..%.2f)" % (lo, hi, min(ratios), max(ratios)))

statics = sorted(set(round(psaif[v]["static"], 3) for v in VARIANTS))
check("device static power is identical in all four variants", len(statics) == 1, str(statics))
check("README device-static value matches the reports", "%.3f W" % statics[0] in readme,
      "reports say %s" % statics)

# Deltas are checked by magnitude and the prose states the direction in words, so
# a sign convention change cannot make a stale sentence pass.
for va, vb in [("V1", "V3"), ("V2", "V4")]:
    d = abs(int(csvr[va]["LUT"]) - int(csvr[vb]["LUT"]))
    check("README memory-knob LUT delta %d (%s -> %s) matches" % (d, va, vb), str(d) in readme,
          "computed %d" % d)
for va, vb in [("V2", "V1"), ("V4", "V3")]:
    d = abs(int(csvr[va]["LUT"]) - int(csvr[vb]["LUT"]))
    check("README multiplier-knob LUT delta %d (%s -> %s) matches" % (d, va, vb), str(d) in readme,
          "computed %d" % d)

wn_lo, wn_hi = min(wns.values()), max(wns.values())
check("README slack range matches", "%.2f-%.2f ns" % (wn_lo, wn_hi) in readme,
      "computed %.2f-%.2f ns" % (wn_lo, wn_hi))
t_lo = min(derived[v]["T"] for v in VARIANTS)
t_hi = max(derived[v]["T"] for v in VARIANTS)
check("README total-latency range matches", "%.2f-%.2f us" % (t_lo, t_hi) in readme,
      "computed %.2f-%.2f us" % (t_lo, t_hi))
e_lo = min(derived[v]["E_saif"] for v in VARIANTS)
e_hi = max(derived[v]["E_saif"] for v in VARIANTS)
check("README lowest-energy value matches", "%.2f uJ" % e_lo in readme, "computed %.2f uJ" % e_lo)
check("README highest-energy value matches", "%.2f uJ" % e_hi in readme, "computed %.2f uJ" % e_hi)

# ------------------------------------------------------------- structure -----
print("\n== structure: counts, constants, cycle arithmetic ==")
tbs = sorted(f for f in os.listdir(os.path.join(ROOT, "tb")) if f.endswith(".v"))
check("5 testbenches exist", len(tbs) == 5, str(tbs))
check("README says '5 self-checking testbenches'", "5 self-checking testbenches" in readme, "")
for tb in tbs:
    check("%s is documented" % tb, tb in readme or tb in reproduce, "not mentioned")

vecs = [f for f in os.listdir(os.path.join(ROOT, "model", "vectors")) if f.endswith(".hex")]
check("26 hex vectors exist", len(vecs) == 26, "found %d" % len(vecs))
check("README says '26 hex vectors'", "26 hex vectors" in readme, "")
# The readout-port limitation is a published claim with a checked-in report;
# keep the number, the report and the wording from drifting apart.
readout_rpt = os.path.join(ROOT, "doc", "readout_path.rpt")
check("doc/readout_path.rpt is checked in", os.path.exists(readout_rpt), "missing")
if os.path.exists(readout_rpt):
    rr = read(readout_rpt)
    check("readout report measures the rd_addr -> rd_data path", "rd_addr" in rr and "rd_data" in rr, "")
    check("readout report shows ~29 ns and no constraint",
          re.search(r"Data Path Delay:\s*2[0-9]\.", rr) is not None and "inf" in rr, "")
check("README and design.md quote the readout measurement",
      "29.3 ns" in readme and "29.3 ns" in design, "")
check("docs do not call the SDF mismatches a simulator artifact",
      not any(s in (readme + reproduce + design)
              for s in ("annotation artifact", "simulator artifact", "not a timing failure")), "")

check("docs describe the ROM knob as RAMB18 vs LUT logic, not distributed RAM",
      "LUT logic" in readme and "LUT logic" in design
      and "distributed RAM (V3" not in readme and "distributed RAM (V3" not in design,
      "readme/design wording does not match the reports")

bar = deadline(read(os.path.join(ROOT, "rtl", "barrett.v")), "verilog")
check("barrett.v has mu = 5039", "5039" in bar or "5039" in read(os.path.join(ROOT, "rtl", "barrett.v")), "")
check("barrett.v code contains no '%' operator", "%" not in bar, "found % in code")
check("barrett.v code contains no '/' operator", "/" not in bar, "found / in code")
check("barrett.v q1 is p[23:10]", "p[23:10]" in bar, "")
check("barrett.v q3 is q2[26:14]", "q2[26:14]" in bar, "")
mu_expr = "(q1 << 12) + (q1 << 10) - (q1 << 6) - (q1 << 4) - q1"
q_expr = "(q3 << 11) + (q3 << 10) + (q3 << 8) + q3"
check("barrett.v expands mu as a shift-add tree", mu_expr in bar, "")
check("barrett.v expands Q as a shift-add tree", q_expr in bar, "")
# the expansions must be exact multiples, for every operand width used
check("mu expansion == 5039*q1 for all 14-bit q1",
      all((q1 << 12) + (q1 << 10) - (q1 << 6) - (q1 << 4) - q1 == 5039 * q1 for q1 in range(1 << 14)), "")
check("Q expansion == 3329*q3 for all 13-bit q3",
      all((q3 << 11) + (q3 << 10) + (q3 << 8) + q3 == 3329 * q3 for q3 in range(1 << 13)), "")


def barrett_py(p, Q=3329):
    q1 = p >> 10
    q2 = (q1 << 12) + (q1 << 10) - (q1 << 6) - (q1 << 4) - q1
    q3 = q2 >> 14
    d = p - ((q3 << 11) + (q3 << 10) + (q3 << 8) + q3)
    return d - Q if d >= Q else d


bad = [p for p in range(0, 1 << 24, 4099) if barrett_py(p) != p % 3329]
bad += [p for p in (0, 1, 3328, 3329, 3330, 2 ** 24 - 1) if barrett_py(p) != p % 3329]
check("Barrett expression == p %% 3329 on a 4k-stride sweep + boundaries", not bad,
      "first failures: %s" % bad[:5])

try:
    import numpy as np
    pp = np.arange(1 << 24, dtype=np.int64)
    d0 = pp - ((pp >> 10) * 5039 >> 14) * 3329
    check("0 <= d0 < 2q over all 2^24 inputs (one subtract suffices)",
          int(d0.min()) >= 0 and int(d0.max()) < 2 * 3329,
          "min=%d max=%d (2q=6658)" % (d0.min(), d0.max()))
    check("the 2q bound is tight (max d0 within 16 of 2q)", int(d0.max()) > 2 * 3329 - 16,
          "max=%d" % d0.max())
except ImportError:
    notes.append("exhaustive d0 bound skipped: numpy not installed")

check("925 cycles == 7x128 butterflies + 7x4 drain + 1", 7 * 128 + 7 * 4 + 1 == CYCLES, "")
check("1186 INTT cycles == 925 + 256 scale issues + 4 drain + 1",
      925 + 256 + 4 + 1 == 1186, "")
check("design.md explains the 925-cycle breakdown", "925" in design and "896" in design, "")
check("results/README/design use the same cycle count",
      all("925" in read(os.path.join(ROOT, p)) for p in ("README.md", "REPRODUCE.txt")), "")
check("README and REPRODUCE state the INTT round trip is 1186 cycles",
      "1186" in readme and "1186" in reproduce, "")

inv128 = pow(128, -1, 3329)
check("128^-1 mod 3329 == %d" % inv128, inv128 == 3303, str(inv128))
check("ntt_top.v scales by 3303", "3303" in deadline(read(os.path.join(ROOT, "rtl", "ntt_top.v")), "verilog"), "")
check("REPRODUCE quotes the measured NTT completion time 23790000",
      "23790000" in reproduce, "")
check("REPRODUCE does not claim the divider baseline used an older RTL",
      "earlier RTL revision" not in reproduce, "stale sentence is back")
# The cycle counts are published numbers, so the testbench must assert them rather
# than print whatever it measured.
tb_top_src = read(os.path.join(ROOT, "tb", "tb_ntt_top.v"))
check("tb_ntt_top.v fails the run if the cycle count moves",
      "cycles !== 925" in tb_top_src and "cycles !== 1186" in tb_top_src, "")
check("tb_ntt_all_vectors.v fails a case if the cycle count moves",
      "cycles !== 925" in read(os.path.join(ROOT, "tb", "tb_ntt_all_vectors.v")), "")
# The SAIF window must be verified, not assumed: a widened RTL would otherwise
# close the trace before `done` and still report power from a partial run.
saif_src = read(os.path.join(ROOT, "synth", "saif_power.sh"))
check("saif_power.sh fails when the SAIF window ends before done",
      "SAIF WINDOW TOO SHORT" in saif_src and "done_ps" in saif_src, "")
check("saif_power.sh fails when the SAIF annotation does not match",
      "SAIF ANNOTATION DID NOT MATCH" in saif_src, "")
# A guard is only worth having if its pattern matches the tool's actual message, so
# run the pattern taken from the script against the line Vivado 2026.1 emits.
guard = re.search(r'grep -qiE "([^"]+)"', saif_src)
vivado_warn = ('WARNING: [Power 33-395] Could not find -strip_path argument '
               '"tb_ntt_top/nope" in net(s).')
check("saif_power.sh's annotation guard matches Vivado 2026.1's warning",
      guard is not None and re.search(guard.group(1), vivado_warn, re.I) is not None,
      "pattern %r does not match %r" % (guard.group(1) if guard else None, vivado_warn))
# And the load-bearing check is positive: SAIF and vectorless power must differ.
check("saif_power.sh compares the SAIF report with the vectorless one",
      "SAIF ANNOTATION PRODUCED VECTORLESS ACTIVITY" in saif_src
      and "power_vectorless.rpt" in saif_src, "")
for v in VARIANTS:
    d = abs(psaif[v]["total"] - pvec[v]["total"])
    check("%s SAIF power differs from vectorless by %.1f mW, so that check can fire" % (v, 1000 * d),
          d > 0.002, "%.4f vs %.4f W" % (psaif[v]["total"], pvec[v]["total"]))

# --------------------------------------------------------------- docs -------
print("\n== docs: the reproduction course and figure are present and complete ==")
lab_dir = os.path.join(ROOT, "doc", "lab")
labs = sorted(f for f in os.listdir(lab_dir) if re.match(r"0\d-.*\.md$", f))
check("seven lab files exist", len(labs) == 7, str(labs))
for n in labs:
    body = read(os.path.join(lab_dir, n))
    check("%s has a prediction and a sign-off" % n,
          "redict" in body and "Sign-off" in body, "missing section")
check("lab index links the seven labs",
      all(os.path.basename(f) in read(os.path.join(lab_dir, "README.md")) for f in labs), "")
check("VERIFICATION.md log exists", os.path.exists(os.path.join(lab_dir, "VERIFICATION.md")), "")
check("talk outline exists", os.path.exists(os.path.join(ROOT, "doc", "talk_outline.md")), "")
fig = os.path.join(ROOT, "doc", "figures", "results.png")
check("results figure exists and is non-trivial",
      os.path.exists(fig) and os.path.getsize(fig) > 10000, "run tools/plot_results.py")
check("README points at the figure", "doc/figures/results.png" in readme, "")
plot_src = read(os.path.join(ROOT, "tools", "plot_results.py"))
labels_block = plot_src.split("LABELS = {")[1].split("}")[0]
check("figure labels use the ROM-LUT wording, not 'dist'",
      "dist" not in labels_block.lower() and "ROM-LUT" in labels_block,
      labels_block.strip()[:60])
check("README points at the lab course", "doc/lab/" in readme, "")
check("README points at the human verification log",
      "doc/lab/VERIFICATION.md" in readme, "")

# --- the claims that were once wrong and must not come back -------------------
check("the Barrett sweep is described as a superset of q^2 coefficient products",
      3329 ** 2 == 11082241 and "11,082,241" in readme and "11,082,241" in design,
      "q^2 = %d" % (3329 ** 2))
check("the old 11,075,585 count is gone",
      not any("11,075,585" in t for t in (readme, design, reproduce,
                                          read(os.path.join(ROOT, "tb", "tb_barrett.v")))), "")
bfs = deadline(read(os.path.join(ROOT, "rtl", "butterfly.v")), "verilog")
check("butterfly instantiates fqmul exactly once (CT and GS share it)",
      len(re.findall(r"fqmul\s+#", bfs)) == 1, str(len(re.findall(r"fqmul\s+#", bfs))))
check("barrett.v refuses a Q other than 3329 at elaboration",
      "Q != 3329" in read(os.path.join(ROOT, "rtl", "barrett.v")), "")

# The DRC story is published, so it is checked: 8 checks, 2 of them blocking.
drc_rpt = os.path.join(ROOT, "doc", "drc_routed.rpt")
check("doc/drc_routed.rpt is checked in", os.path.exists(drc_rpt), "missing")
if os.path.exists(drc_rpt):
    dr = read(drc_rpt)
    check("DRC report has the documented 8 checks", "Checks found: 8" in dr,
          "count differs")
    check("DRC report contains the two blocking rules",
          "NSTD-1" in dr and "UCIO-1" in dr, "")
    check("DRC report blocks bitstream generation",
          "fail to generate a bitstream" in dr, "")
check("docs state that no bitstream is produced",
      "NSTD-1" in readme and "NSTD-1" in design, "")

print("\n== shape of the design: nothing silently changed ==")
ntt = deadline(read(os.path.join(ROOT, "rtl", "ntt_top.v")), "verilog")
check("coefficient RAM is 256 x 12", re.search(r"reg\s*\[11:0\]\s*ram\s*\[0:255\]", ntt) is not None, "")
check("zeta ROM is 128 x 12", re.search(r"reg\s*\[11:0\]\s*rom\s*\[0:127\]", ntt) is not None, "")
check("USE_DSP is a module parameter", re.search(r"parameter\s+USE_DSP", ntt) is not None, "")
check("ROM_BRAM selects the memory knob", "ROM_BRAM" in ntt and "ram_style" in ntt, "")
check("exactly one butterfly instance", len(re.findall(r"butterfly\s+#", ntt)) == 1, "")
# Interface contracts that were once violated and must stay fixed.
check("ntt_top.v latches mode_ct for the run",
      re.search(r"mode_r\s*<=\s*mode_ct", ntt) is not None and "mode_r ?" in ntt, "")
check("ntt_top.v only accepts wr_en while idle",
      "wr_en && st == S_IDLE" in ntt, "")
check("ntt_top.v drives the writeback from the butterfly's own valid",
      "if (bf_vld)" in ntt and "wv2" not in ntt, "")
check("ntt_top.v FSM default branch returns to idle and clears the run signals",
      "default: begin" in ntt
      and "st<=S_IDLE; trig<=0; done<=0; bf_valid<=0;" in ntt, "")
check("no published text still claims the pipeline depth is not restated",
      not any(s in t for t in (ntt, design, readme)
              for s in ("no longer restates the pipeline depth",
                        "not restated in the FSM",
                        "no longer duplicated in the top level")),
      "the address/mode alignment and the drain still assume two cycles")

# ------------------------------------------------------- stale claims ------
print("\n== stale claims: old numbers must have left, not just been joined ==")
talk = read(os.path.join(ROOT, "doc", "talk_outline.md"))
published = {"README.md": readme, "REPRODUCE.txt": reproduce,
             "doc/design.md": design, "doc/talk_outline.md": talk}
for pat in ("2.86-5.57", "58.3-69.3", "15.858", "13.71 "):
    check("no published doc still quotes %r (a v1.0.0 value)" % pat,
          not any(pat in t for t in published.values()),
          ", ".join(k for k, t in published.items() if pat in t))
stale_pct = re.compile(r"(?:~|about )?4\s*%\s*(?:power\s*)?spread|within 4\s*%")
check("no published doc still says the SAIF spread is 4% (it is 3%)",
      not any(stale_pct.search(t) for t in published.values()),
      ", ".join(k for k, t in published.items() if stale_pct.search(t)))
# Any "x.xx-y.yy ns" range in the docs has to be the measured slack range, so a
# new stale copy fails here rather than only when someone reads the line.
rng = re.compile(r"(\d+\.\d+)-(\d+\.\d+) ns")
for name, text in published.items():
    for a, b in rng.findall(text):
        check("%s quotes the measured slack range %s-%s ns" % (name, a, b),
              abs(float(a) - wn_lo) < 0.005 and abs(float(b) - wn_hi) < 0.005,
              "measured %.3f-%.3f ns" % (wn_lo, wn_hi))

# ------------------------------------------------------------------ spec -----
print("\n== spec: design.md 'Spec deltas' against doc/spec.pdf ==")
spec_pdf = os.path.join(ROOT, "doc", "spec.pdf")
have_pdftotext = subprocess.run(["which", "pdftotext"], capture_output=True).returncode == 0
if os.path.exists(spec_pdf) and have_pdftotext:
    spec = subprocess.run(["pdftotext", "-layout", spec_pdf, "-"],
                          capture_output=True, text=True).stdout
    check("spec.pdf is readable and non-trivial", len(spec.strip()) > 500, "%d chars" % len(spec.strip()))
    check("spec.pdf asks for UART output (so the delta is real)", "UART" in spec, "")
    check("spec.pdf names 1441 (so the delta is real)", "1441" in spec, "")
    check("spec.pdf lists BASEMUL in the FSM", "BASEMUL" in spec, "")
    check("spec.pdf lists LOAD and STORE in the FSM", "LOAD" in spec and "STORE" in spec, "")
    check("spec.pdf fixes q=3329, n=256, 12-bit coefficients",
          "3329" in spec and "256" in spec and "12" in spec, "")
    check("design.md discloses all four deltas",
          all(k in design for k in ("LOAD", "BASEMUL", "UART", "1441")), "")
else:
    notes.append("spec check skipped: doc/spec.pdf or pdftotext unavailable")

print()
for n in notes:
    print("NOTE: " + n)
if fails:
    print("AUDIT FAIL: %d claim(s) not verified:" % len(fails))
    for f in fails:
        print("  - " + f)
    sys.exit(1)
print("AUDIT PASS: results.csv, README and REPRODUCE agree with the raw reports.")
