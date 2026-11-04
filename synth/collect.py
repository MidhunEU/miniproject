"""collect.py - parse Vivado reports into results.csv + ASSERT knob effects.
Run from synth/ (or anywhere: paths are script-relative). Fmax = 1/(20ns - WNS).
T = 925/Fmax. E_A = P_vec*T (Level-A vectorless). SAIF columns come from
power_saif.rpt and stay blank until ./saif_power.sh has run.
"""
import re, os, csv, sys
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "results")
PERIOD = 20.0  # ns (50 MHz target)
CYCLES = 925   # measured in tb_ntt_top (forward NTT)

def grab(path, pat):
    with open(path) as f:
        txt = f.read()
    m = re.search(pat, txt)
    if not m:
        raise SystemExit(f"PARSE FAIL: {pat} in {path}")
    return m

rows = []
for v in ["V1", "V2", "V3", "V4"]:
    d = os.path.join(R, v)
    util = open(os.path.join(d, "util.rpt")).read()
    def num(p2):
        m = re.search(p2, util)
        return int(m.group(1)) if m else 0
    lut = num(r"\|\s*Slice LUTs\s*\|\s*(\d+)")
    ff = num(r"\|\s*Slice Registers\s*\|\s*(\d+)")
    dsp = num(r"\|\s*DSPs\s*\|\s*(\d+)")
    m = re.search(r"\|\s*Block RAM Tile\s*\|\s*([\d.]+)", util)  # may be "0.5"
    bram = float(m.group(1)) if m else 0.0
    timing = open(os.path.join(d, "timing.rpt")).read()
    m = re.search(r"^clk\s+([-\d.]+)", timing, re.M)  # per-clock WNS row
    if not m:
        raise SystemExit(f"PARSE FAIL: clk WNS row in {d}/timing.rpt")
    wns = float(m.group(1))
    pw = open(os.path.join(d, "power_vectorless.rpt")).read()
    m = re.search(r"Total On-Chip Power \(W\)\s*\|\s*([0-9.]+)", pw)
    if not m:
        m = re.search(r"Total on-chip power:\s*([0-9.]+)", pw)
    p = float(m.group(1))
    fmax = 1000.0 / (PERIOD - wns)  # MHz
    t_us = CYCLES / fmax  # us (cycles / MHz)
    e_uj = p * t_us  # W*us = uJ
    psaif = None
    ps_path = os.path.join(d, "power_saif.rpt")
    if os.path.exists(ps_path):
        m = re.search(r"Total On-Chip Power \(W\)\s*\|\s*([0-9.]+)", open(ps_path).read())
        if m:
            psaif = float(m.group(1))
    e_saif = round(psaif * t_us, 4) if psaif else ""
    rows.append([v, lut, ff, dsp, bram, round(wns, 3), round(fmax, 1), round(t_us, 3), round(p, 4), round(e_uj, 4), round(psaif, 4) if psaif else "", e_saif])

# ASSERTS: knobs must be real
dsp = {r[0]: r[3] for r in rows}
bram = {r[0]: r[4] for r in rows}
assert dsp["V1"] > 0 and dsp["V3"] > 0, f"DSP knob broken: {dsp}"
assert dsp["V2"] == 0 and dsp["V4"] == 0, f"LUT knob broken: {dsp}"
assert bram["V1"] > 0 and bram["V2"] > 0, f"BRAM knob broken: {bram}"
assert bram["V3"] == 0 and bram["V4"] == 0, f"dist-RAM knob broken: {bram}"

with open(os.path.join(R, "results.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["variant", "LUT", "FF", "DSP", "BRAM", "WNS_ns", "Fmax_MHz", "T_us_925cyc", "P_vec_W", "E_A_uJ", "P_saif_W", "E_saif_uJ"])
    w.writerows(rows)
print("variant LUT FF DSP BRAM WNS Fmax T(us) P_vec E_A P_saif E_saif")
for r in rows:
    print(r)
print("ASSERTS PASS: MULT + MEM knobs real. -> results/results.csv")
