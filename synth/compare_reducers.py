"""compare_reducers.py - before/after table: divider baseline vs shift-add Barrett.
Reads synth/reducer_baseline/results.csv and synth/results/results.csv.
Run from anywhere (paths are script-relative).
"""
import csv
import os

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.join(HERE, "reducer_baseline", "results.csv")
CURR = os.path.join(HERE, "results", "results.csv")


def load(path):
    with open(path) as f:
        return {r["variant"]: r for r in csv.DictReader(f)}


def fmt(v):
    return f"{float(v):.4f}"


base = load(BASE)
curr = load(CURR)
cols = ["LUT", "FF", "DSP", "BRAM", "WNS_ns", "Fmax_MHz",
        "T_us_925cyc", "P_vec_W", "E_A_uJ", "P_saif_W", "E_saif_uJ"]

print(f"{'variant':7s} {'metric':12s} {'divider':>10s} {'barrett':>10s} {'delta':>10s}")
for v in ["V1", "V2", "V3", "V4"]:
    for k in cols:
        b = float(base[v][k]) if base[v][k] != "" else 0.0
        c = float(curr[v][k]) if curr[v][k] != "" else 0.0
        print(f"{v:7s} {k:12s} {fmt(b):>10s} {fmt(c):>10s} {c - b:+10.4f}")
