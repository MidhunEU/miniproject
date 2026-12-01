# A Pipelined-Datapath Iterative NTT Accelerator for ML-KEM

**Area and SAIF power characterization on Zynq-7000 (xc7z020clg400-1), Vivado 2026.1.**

License: MIT (see `LICENSE`).

> **Everything here is checked, not trusted.** `python3 tools/audit.py`
> re-derives every number in this file from the raw Vivado reports, and
> `doc/lab/` is a seven-lab course that rebuilds the whole flow by hand in the
> GUI. `doc/lab/VERIFICATION.md` is where a human records their own runs.

## Overview

This repository contains a small, complete, reproducible NTT accelerator for
ML-KEM/Kyber (q = 3329, n = 256) and an activity-annotated power study of four
implementation variants.

The question it asks is: **at a fixed small architecture point, do the obvious
area optimizations (DSP, memory placement) also reduce energy?** On this design
point the answer is no: they move area and Fmax, but the SAIF power stays
within a few percent.

## Scope

Included:

- a single-butterfly, iterative transform engine with a 2-stage pipelined
  multiply/reduce datapath (one butterfly issued per cycle);
- four placed-and-routed variants that change two implementation knobs
  (DSP vs LUT multiplier, BRAM vs LUT-logic zeta ROM);
- a vectorless and SAIF power comparison, with the flow, scripts, vectors,
  and reports checked in.

Not included:

- a new NTT architecture, or an area-time novelty claim;
- a full ML-KEM implementation (key generation, encapsulation, decapsulation);
- a bitstream: `report_drc` returns `NSTD-1`/`UCIO-1` on all 79 ports (no pins,
  `synth/ntt.xdc` is one clock line) plus `ZPS7-1` (no PS7 block), and Vivado
  refuses bitstream generation in that state by design. `doc/drc_routed.rpt` is
  the evidence; `doc/design.md` lists what the board phase must add first;
- board measurement: the power numbers are tool estimates from real activity,
  not a current-probe measurement;
- constant-time or side-channel analysis.

## Design

See `doc/design.md` for the block diagram and datapath details.

- `rtl/ntt_top.v`: 7-layer iterative FSM, in-place 256 x 12 coefficient RAM,
  128 x 12 zeta ROM, CT forward / GS inverse with a final `128^-1` scale pass.
- `rtl/butterfly.v`: mode-selected CT/GS butterfly sharing one `fqmul`.
- `rtl/fqmul.v`: 2-stage multiply -> reduce pipeline, 1 result/cycle.
- `rtl/barrett.v`: shift-add Barrett reduction (no divider, no `%`).
  For q = 3329: mu = floor(2^24/q) = 5039, `q1 = p >> 10`, `q3 = (q1*mu) >> 14`.
  Both constant multiplies are expanded into shifts and adds, and the estimate
  leaves `d < 2q`, so one conditional subtract finishes it. Verified
  exhaustively over all 2^24 = 16,777,216 24-bit inputs
  (`tb/tb_barrett.v`), which is a superset of the 11,075,585 possible
  coefficient products.

Variants:

| Variant | Multiplier | Zeta ROM |
|---|---|---|
| V1 | DSP48 | BRAM |
| V2 | LUT | BRAM |
| V3 | DSP48 | LUT logic |
| V4 | LUT | LUT logic |

The `USE_DSP` knob covers the whole `fqmul` datapath. In V1/V3 Vivado also
absorbs the Barrett final subtract into a DSP48, so the reported DSP count is
not the number of multipliers; V2/V4 keep all arithmetic in LUTs.

`fqmul` computes `a * b` in every variant; the LUT variant is the same parallel
multiplier with `use_dsp = "no"`, so Vivado infers it out of LUTs instead of
serialising it into a shift-add chain. Shift-add logic exists only in the
Barrett reducer, where the two constant multiplies really are expanded into
shifts and adds.

The coefficient RAM is 2-read/2-write and maps to registers on 7-series
(Vivado Synth 8-4767), in every variant. That is a disclosed property of this
architecture; it is also why the memory knob is the zeta ROM rather than the
coefficient store.

Forward NTT latency is 925 cycles (896 butterfly issues + 7 x 4 drain cycles
+ 1). INTT adds a 256-cycle scale pass. The readout port (`rd_addr`/`rd_data`)
lets the gate-level testbench, and a future board flow, read the RAM without
hierarchical pokes, and the `wr_en`/`wr_addr`/`wr_data` port loads coefficients
at run time, so a vector no longer has to be baked into the RAM init.

The readout port is a 256:1 combinational mux from an input pin to an output
pin, so it is not a timed path: `report_timing -from rd_addr -to rd_data` gives
30.6 ns at the slow corner (4.6 ns logic, 26.0 ns routing, slack infinite; see
`doc/readout_path.rpt`). Anything that samples `rd_data` faster than about
31 ns reads the previous address's data. The clocked datapath is unaffected,
but a board wrapper must register `rd_data` or treat the readout as a slow
handshake — this is a known, measured limitation, not a modelling choice.

## Results

One routed result per variant on xc7z020clg400-1 at 20 ns target (50 MHz).
`T` is 925 cycles / Fmax (13.35-15.86 us across the variants), `E = P x T`. Full
CSV and raw Vivado reports are in `synth/results/`.

| Variant | LUT | FF | DSP | BRAM | Fmax (MHz) | T (us) | P_vec (W) | P_SAIF (W) | E_SAIF (uJ) |
|---|---|---|---|---|---|---|---|---|---|
| V1 | 14366 | 3389 | 2 | 0.5 | 58.3 | 15.858 | 0.265 | 0.195 | 3.092 |
| V2 | 14577 | 3440 | 0 | 0.5 | 64.9 | 14.262 | 0.273 | 0.198 | 2.824 |
| V3 | 13335 | 3403 | 2 | 0.0 | 67.5 | 13.710 | 0.252 | 0.193 | 2.646 |
| V4 | 13871 | 3437 | 0 | 0.0 | 69.3 | 13.351 | 0.282 | 0.190 | 2.537 |

These numbers are from the present RTL, which differs from the first release in
two ways: the INTT scale pass now reuses the CT/GS multiplier instead of
instantiating a second `fqmul` (DSP 4 -> 2 in V1/V3), and coefficients can be
loaded at run time through `wr_en`, which adds a third write source to the
register-file coefficient RAM (+1.5k to +2.6k LUTs, +12% to +22%). Timing moved
in both directions (V1 -7.0 MHz, V3 +5.1 MHz), so the earlier table is not
directly comparable.

Readings:

- **SAIF power is flat across the knobs.** 0.190-0.198 W, a 4% spread, even
  though the knobs move DSP, BRAM, and Fmax. Of that, 0.106 W is device static
  in every variant; the DSP48s and the half BRAM tile are 2 of 220 and 0.5 of
  140 of the available resources. On a device this idle, swapping them for LUTs
  changes neither supply scale nor leakage.
- **The vectorless estimate is 31-48% high.** 0.252-0.282 W vs 0.190-0.198 W
  SAIF. It assumes generic toggle rates and no activity shape, which for a
  27%-utilized fabric over-reports dynamic power. It is still useful as a
  pre-routing sanity check and is reported here because it is what the tool
  produces in the same run as area and timing.
- **Ranking depends on the metric.** V4 has the lowest SAIF energy (2.54 uJ)
  and the highest Fmax   (69.3 MHz); V3 is the smallest (13,335 LUTs); V1 is slowest (58.3 MHz) and
  most energy-hungry (3.09 uJ). The smallest variant is not the lowest-energy
  one.
- **The memory knob is now the stronger of the two.** Taking the zeta ROM out
  of block RAM (V1 -> V3, V2 -> V4) removes 1031 and 706 LUTs, raises Fmax by
  9.2 and 4.4 MHz, and lowers SAIF energy by 0.45 and 0.29 uJ. This is the
  reverse of the first release's result, where the BRAM ROM was cheaper; the
  direction flipped after the coefficient RAM gained its `wr_en` write port.
  What the "LUT" side actually is matters: the ROM is read-only, so without
  the BRAM hint Vivado constant-folds it into a LUT network rather than LUTRAM
  (`util.rpt` reports `LUT as Memory = 0` in all four variants, and one RAMB18
  in V1/V2). So this pair compares a RAMB18 plus its read path against LUT
  logic, not BRAM against distributed RAM. The tile freed is 0.5 of 140.
- **The multiplier knob still trades LUTs for energy and speed.** Switching the
  multiplier from LUT to DSP48 (V2 -> V1, V4 -> V3) removes 211 and 536 LUTs
  (1.4% and 3.9% of the LUT variants), but costs +0.27 uJ and +0.11 uJ of SAIF
  energy and 6.6 and 1.8 MHz of Fmax. On a part this idle, spending a DSP48 to
  save LUTs does not pay for itself in energy.
- All four variants meet the 50 MHz constraint with 2.86-5.57 ns of slack.

`doc/figures/results.png` is the same table as a bar chart, and is regenerated
from `results.csv` by `tools/plot_results.py` — a figure that disagrees with the
CSV is a bug, not a styling choice.

## Reducer comparison

The pre-Barrett design reduced with Verilog `%`, which Vivado maps to a
divider. The current design replaces it with the shift-add reducer above. Both
flows are reproducible: the divider reports and source are checked into
`synth/reducer_baseline/`, and `synth/compare_reducers.py` regenerates the
table.

Both sides of this table are built from the **same** RTL: the divider column is
the present `rtl/` with `rtl/barrett.v` replaced by
`synth/reducer_baseline/barrett_percent.v`, rebuilt by
`synth/reducer_baseline/run_baseline.sh` in a scratch tree so it cannot disturb
`synth/results/`. `synth/reducer_baseline/PROVENANCE.txt` records a comment-
stripped hash of the RTL it was built from, and `tools/audit.py` recomputes that
hash over `rtl/` and fails if the two ever diverge. So each pair below differs in
the reducer alone.

| Variant | LUT | DSP | Fmax (MHz) | P_SAIF (W) | E_SAIF (uJ) |
|---|---|---|---|---|---|
| V1 divider | 14544 | 1 | 66.9 | 0.199 | 2.753 |
| V1 Barrett | 14366 | 2 | 58.3 | 0.195 | 3.092 |
| V2 divider | 13155 | 0 | 65.0 | 0.193 | 2.747 |
| V2 Barrett | 14577 | 0 | 64.9 | 0.198 | 2.824 |
| V3 divider | 12977 | 1 | 67.9 | 0.192 | 2.616 |
| V3 Barrett | 13335 | 2 | 67.5 | 0.193 | 2.646 |
| V4 divider | 13706 | 0 | 66.6 | 0.199 | 2.763 |
| V4 Barrett | 13871 | 0 | 69.3 | 0.190 | 2.537 |

What the comparison shows:

- **The divider was not the problem.** The `%` reducer is one multiply-reduce
  datapath shared by every butterfly, and Vivado infers a divider that closes
  timing at 65.0-67.9 MHz, i.e. in the same range as the Barrett design. Removing
  it does not buy a speed win: Fmax moves **both ways** across the variants
  (-8.6 MHz in V1, +2.7 MHz in V4), which is what you expect from layout noise
  rather than from a datapath change.
- **The energy difference is inside the noise.** 0.192-0.199 W on the divider
  side against 0.190-0.198 W with Barrett; at Fmax the energy delta ranges from
  -0.23 uJ to +0.34 uJ. Neither reducer wins.
- **The real cost is area, and it is asymmetric.** Barrett costs 165 to 1422
  LUTs in three of the four variants (+11% in V2), and saves 178 in V1. A
  divider inferred by the tool and a hand-written shift-add tree are simply not
  the same shape of logic, and which one is smaller depends on the surrounding
  variant.
- **So why change it? Portability and predictability, not PPA.** The Barrett
  reducer contains no divide and no `%`, so it does not depend on the tool's
  divider inference staying the same across versions or targets, and its
  behaviour is fixed by constants that are verified over all 2^24 inputs. That
  is a software-quality argument, and this table is the evidence that it is not
  also a performance argument.
- **The DSP delta is a subtractor, not a multiplier.** The Barrett variant maps
  the final wide subtract into a DSP48 in V1/V3 (+1 DSP each: 1 -> 2), which is
  why the DSP column rises while no additional multiplier is inferred.
- Both reductions produce bit-identical output; only the implementation
  changed.

## Related work

In the works surveyed for this project, energy is rarely a first-class design
objective; area and area-time are the usual metrics. This table positions the
study; it does not claim a research gap.

| Work | Contribution | Reports energy? |
|---|---|---|
| ePrint 2024/1367, *A Better Kyber Butterfly for FPGAs* | 49-LUT butterfly (LUT-RED + K-RED); smallest published butterfly | No |
| Kamucheka et al., 2022 | Masked pure-hardware Kyber; 4-stage pipelined Montgomery reduction | No |
| Vortex PQC Unit, arXiv 2609.22343 (2026) | 3-stage pipelined Barrett; 134 logic cells; formal proof of the q=3329 butterfly | No (physical power not measured) |
| Bertels, ePrint 2025/1763 | DSP-free, LUT-only NTT; area-delay product | No (area claim) |
| Xing and Li, TCHES 2021 | Basemul 5->4 Karatsuba; full ML-KEM-768 | No |

This project does not compete with those area-time results. It contributes a
reproducible SAIF flow and a small estimated comparison on one part, with all
artifacts checked in.

## Non-claims and threats to validity

Non-claims:

- No new butterfly, reduction, memory, or FSM architecture is claimed; the
  components are standard and the related work above contains them.
- No area-optimality claim: the design is a single butterfly with a
  register-file coefficient store, and published NTTs are smaller/faster.
- No board-measured power claim: SAIF is activity-annotated estimation.
- No side-channel or constant-time claim.
- No board-ready interface claim: the readout port is unconstrained and too slow
  to sample at 50 MHz without a register (see above).

Threats to validity:

- **Estimates, not measurements.** Vectorless power is a tool guess; SAIF is
  better but still an estimate. The gap between them (see Results) is larger
  than the differences between variants.
- **One activity trace.** SAIF activity comes from one random input vector.
  A different trace could move the dynamic power.
- **One architecture point.** All four variants share the same FSM and
  memory organization, so the study cannot separate parallelism from
  multiplier style.
- **Energy at Fmax.** `E = P_saif x 925/Fmax` uses the estimated SAIF power
  at 50 MHz and the timing-derived Fmax; it is a normalized comparison, not a
  measured joule count at the maximum clock.
- **Tool variance.** Synthesis seed and placement variance were not
  characterized; the numbers are one routed result per variant.
- **The readout port has no timing guarantee.** It is combinatorial from
  `rd_addr` to `rd_data` and unconstrained, measured at 30.6 ns on the slow
  corner (`doc/readout_path.rpt`). This is why SDF-annotated gate-level runs
  capture 9-67/256 wrong values: the testbench samples it 25 ns after changing
  the address, inside the path delay. It is a real property of the port, not
  simulator noise, and it is why power activity comes from the unannotated run
  (which passes 256/256). The clocked datapath itself closes at 50 MHz with
  2.86-5.57 ns of slack.

## Reproduce

Three commands, from a clean clone:

```bash
python3 model/gen_vectors.py     # golden vectors, 6/6 vs a schoolbook oracle
cd synth && ./run_all.sh         # V1..V4 synth + place + route + area/timing
./saif_power.sh                  # gate-level activity -> SAIF power
```

Then:

```bash
python3 tools/audit.py           # re-derive every published number from the reports
python3 synth/check_expected.py  # is my build the same answer as the checked-in one?
cat results/results.csv
```

Step-by-step reproductions, including the GUI path and the expected output at
 every step, are in `doc/lab/`. `REPRODUCE.txt` is the command-only version.

`run_all.sh` deletes the previous `power_saif.rpt`/`.saif.gz` before rebuilding,
so the CSV can never mix old activity with new area/timing. `saif_power.sh`
regenerates both and refreshes the CSV.

On Ubuntu, if the xsim link step fails:
`export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu`.

`tools/scrub_reports.py` strips the hostname and absolute path from the report
headers; run it after regenerating reports if you plan to share them.

## Repository layout

- `model/` - golden model (plain `% 3329` Python) and 26 hex vectors.
- `rtl/` - the design, start at `ntt_top.v`.
- `tb/` - 5 self-checking testbenches; each prints PASS/FAIL with counts (includes full 6-vector sweep in `tb_ntt_all_vectors.v`).
- `synth/` - one flow: `synth_one.tcl` + `ntt.xdc`; `run_all.sh` builds
  V1..V4; `saif_power.sh` produces the SAIF reports; `collect.py` parses them
  into `results/results.csv`; `check_expected.py` compares a fresh build to
  `expected_baseline.csv` with stated tolerances. `reducer_baseline/` holds the
  divider variant and `run_baseline.sh`, which rebuilds it against the current
  RTL in a scratch tree.
- `tools/` - `audit.py` (every published number, re-derived from the reports),
  `scrub_reports.py` (hostname/path scrubber), `plot_results.py` (the results
  figure).
- `doc/` - `design.md`, the `lab/` course, `talk_outline.md`, `figures/`,
  `gui_steps.txt` (now an index into `lab/`).
- `REPRODUCE.txt` - commands and expected output for the full flow.

## Troubleshooting

- xsim "Failed to link": relaunch from a terminal after
  `export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu`.
- `$readmemh` file-not-found in the GUI: copy the needed `.hex` files into
  `<project>.sim/sim_1/behav/xsim/`.
- `collect.py` exits: a knob broke (DSP/BRAM counts wrong); read the message,
  do not hand-edit the CSV.
- `clockInfo.txt`, `.Xil/`, `vivado*.jou/log`, `routed.dcp` are generated;
  they are gitignored.

## Future work

- 2 or 4 parallel butterflies, to turn the area-throughput-energy comparison
  into a real design-space study (the current single engine is one point).
- Montgomery or K-RED reduction, compared against the shift-add Barrett.
- AXI-Stream or UART wrapper and board current measurement.
- A larger multi-configuration design-space sweep with a multi-level power
  methodology.
- Side-channel / constant-time analysis.
- Synthesis-seed and placement variance.

## License

MIT. See `LICENSE`.
