"""plot_results.py - draw the comparison figure from synth/results/results.csv.

Three panels, one bar per variant: area (LUTs), speed (Fmax), and energy at Fmax
(SAIF). Nothing is hard-coded: if the CSV changes, the figure changes with it,
which is the point - a figure that disagrees with results.csv is a bug.

Run:  python3 tools/plot_results.py            -> doc/figures/results.png
      python3 tools/plot_results.py --out x.png
Requires matplotlib (already used by the batch flow's host; the repo itself
needs only Python 3 for everything else).
"""

import argparse
import csv
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV = os.path.join(ROOT, "synth", "results", "results.csv")
DEFAULT_OUT = os.path.join(ROOT, "doc", "figures", "results.png")

# The ROM side is "LUT logic", not distributed RAM: the ROM is read-only, so
# Vivado constant-folds it (util.rpt reports LUT as Memory = 0). Keep these
# labels consistent with README/design.md wording.
LABELS = {
    "V1": "V1\nDSP\nBRAM",
    "V2": "V2\nLUT\nBRAM",
    "V3": "V3\nDSP\nROM-LUT",
    "V4": "V4\nLUT\nROM-LUT",
}
COLORS = ["#3b6ea5", "#8fb3d9", "#3b6ea5", "#8fb3d9"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", default=CSV)
    ap.add_argument("--out", default=DEFAULT_OUT)
    args = ap.parse_args()

    with open(args.csv) as f:
        rows = {r["variant"]: r for r in csv.DictReader(f)}
    order = [v for v in ["V1", "V2", "V3", "V4"] if v in rows]
    x = range(len(order))

    lut = [int(rows[v]["LUT"]) for v in order]
    fmax = [float(rows[v]["Fmax_MHz"]) for v in order]
    saif = [rows[v]["P_saif_W"] for v in order]
    has_saif = all(s != "" for s in saif)
    energy = [float(rows[v]["E_saif_uJ" if has_saif else "E_A_uJ"]) for v in order]

    fig, axes = plt.subplots(1, 3, figsize=(11.0, 3.6))
    panels = [
        (axes[0], lut, "LUTs", "{:.0f}", int(max(lut) * 1.18)),
        (axes[1], fmax, "Fmax (MHz)", "{:.1f}", max(fmax) * 1.18),
        (axes[2], energy, "Energy at Fmax (uJ)" + ("" if has_saif else "\n(vectorless)"),
         "{:.2f}", max(energy) * 1.22),
    ]
    for ax, vals, ylabel, fmt, top in panels:
        bars = ax.bar(x, vals, color=COLORS[:len(order)], width=0.62)
        ax.set_xticks(list(x))
        ax.set_xticklabels([LABELS[v] for v in order], fontsize=8)
        ax.set_ylabel(ylabel, fontsize=9)
        ax.set_ylim(0, top)
        ax.tick_params(axis="y", labelsize=8)
        for b, val in zip(bars, vals):
            ax.annotate(fmt.format(val), (b.get_x() + b.get_width() / 2, val),
                        textcoords="offset points", xytext=(0, 2),
                        ha="center", fontsize=8)
        for spine in ("top", "right"):
            ax.spines[spine].set_visible(False)
        ax.grid(axis="y", color="0.9", linewidth=0.7)
        ax.set_axisbelow(True)

    axes[0].set_title("Area", fontsize=10)
    axes[1].set_title("Speed", fontsize=10)
    axes[2].set_title("Energy", fontsize=10)
    fig.suptitle("ML-KEM NTT, xc7z020clg400-1, 50 MHz constraint: "
                 "two knobs, four variants", fontsize=10)
    fig.tight_layout(rect=(0, 0, 1, 0.93), w_pad=2.0)
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    fig.savefig(args.out, dpi=160)
    print("wrote " + os.path.relpath(args.out, ROOT))
    print("source: " + os.path.relpath(args.csv, ROOT))


if __name__ == "__main__":
    main()
