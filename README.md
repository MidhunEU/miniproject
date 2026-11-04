# A Pipelined-Datapath Iterative NTT Accelerator for ML-KEM

**Area and SAIF power characterization on Zynq-7000 (xc7z020clg400-1), Vivado 2026.1.**

License: MIT (see `LICENSE`).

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
  (DSP vs LUT multiplier, BRAM vs distributed zeta ROM);
- a vectorless and SAIF power comparison, with the flow, scripts, vectors,
  and reports checked in.

Not included:

- a new NTT architecture, or an area-time novelty claim;
- a full ML-KEM implementation (key generation, encapsulation, decapsulation);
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
| V2 | LUT shift-add | BRAM |
| V3 | DSP48 | distributed |
| V4 | LUT shift-add | distributed |

The `USE_DSP` knob covers the whole `fqmul` datapath. In V1/V3 Vivado also
absorbs the Barrett final subtract into a DSP48, so the reported DSP count is
not the number of multipliers; V2/V4 keep all arithmetic in LUTs.

The coefficient RAM is 2-read/2-write and maps to registers on 7-series
(Vivado Synth 8-4767), in every variant. That is a disclosed property of this
architecture; it is also why the memory knob is the zeta ROM rather than the
coefficient store.

Forward NTT latency is 925 cycles (896 butterfly issues + 7 x 4 drain cycles
+ 1). INTT adds a 256-cycle scale pass. The readout port (`rd_addr`/`rd_data`)
lets the gate-level testbench, and a future board flow, read the RAM without
hierarchical pokes.

## Results

One routed result per variant on xc7z020clg400-1 at 20 ns target (50 MHz).
`T` is 925 cycles / Fmax, `E = P x T`. Full CSV and raw Vivado reports are in
`synth/results/`.

| Variant | LUT | FF | DSP | BRAM | Fmax (MHz) | T (us) | P_vec (W) | P_SAIF (W) | E_SAIF (uJ) |
|---|---|---|---|---|---|---|---|---|---|
| V1 | 11746 | 3423 | 4 | 0.5 | 65.3 | 14.17 | 0.221 | 0.184 | 2.607 |
| V2 | 12240 | 3484 | 0 | 0.5 | 72.1 | 12.835 | 0.227 | 0.189 | 2.426 |
| V3 | 11874 | 3414 | 4 | 0.0 | 62.4 | 14.818 | 0.223 | 0.188 | 2.786 |
| V4 | 12251 | 3479 | 0 | 0.0 | 63.9 | 14.482 | 0.226 | 0.190 | 2.752 |

Readings:

- **SAIF power is flat across the knobs.** 0.184-0.190 W, a 3% spread, even
  though the knobs move DSP, BRAM, and Fmax. The DSP48s and the half BRAM
  tile are 4 of 220 and 0.5 of 140 of the available resources; on a device
  this idle, swapping them for LUTs changes neither supply scale nor leakage.
- **The vectorless estimate is 20% high.** 0.221-0.227 W vs 0.184-0.190 W
  SAIF. It assumes generic toggle rates and no activity shape, which for a
  22%-utilized fabric over-reports dynamic power. It is still useful as a
  pre-routing sanity check and is reported here because it is what the tool
  produces in the same run as area and timing.
- **Ranking depends on the metric.** V2 has the lowest SAIF energy (2.43 uJ)
  and the highest Fmax; V1 uses 4% fewer LUTs and no multiplier logic. The
  smallest, the fastest, and the lowest-energy variants are not the same one.
- **The memory knob is the weaker of the two.** Moving the zeta ROM to
  distributed RAM (V1 -> V3, V2 -> V4) costs +0.18 uJ and +0.33 uJ of SAIF
  energy respectively, and drops Fmax by 2.9 and 8.2 MHz. The BRAM tile it
  frees is 0.5 of 140, against 4 of 220 DSPs in the multiplier knob, so the
  memory knob buys very little and costs measurable timing.
- **The multiplier knob trades LUTs for energy and speed.** Switching the
  multiplier from LUT to DSP48 (V2 -> V1, V4 -> V3) removes 494 and 377 LUTs
  (4.0% and 3.1% of V2's 12,240), but costs +0.18 uJ and +0.03 uJ of SAIF
  energy and 1.5-6.8 MHz of Fmax. On a part this idle, spending a DSP48 to
  save LUTs does not pay for itself in energy.
- All four variants meet the 50 MHz constraint with 3.98-6.12 ns of slack.

## Reducer comparison

The pre-Barrett design reduced with Verilog `%`, which Vivado maps to a
divider. The current design replaces it with the shift-add reducer above. Both
flows are reproducible: the divider reports and source are checked into
`synth/reducer_baseline/`, and `synth/compare_reducers.py` regenerates the
table.

| Variant | LUT | DSP | Fmax (MHz) | P_SAIF (W) | E_SAIF (uJ) |
|---|---|---|---|---|---|
| V1 divider | 11875 | 2 | 73.5 | 0.184 | 2.315 |
| V1 Barrett | 11746 | 4 | 65.3 | 0.184 | 2.607 |
| V2 divider | 12159 | 0 | 72.1 | 0.185 | 2.374 |
| V2 Barrett | 12240 | 0 | 72.1 | 0.189 | 2.426 |
| V3 divider | 12197 | 2 | 69.1 | 0.191 | 2.558 |
| V3 Barrett | 11874 | 4 | 62.4 | 0.188 | 2.786 |
| V4 divider | 12257 | 0 | 72.8 | 0.184 | 2.336 |
| V4 Barrett | 12251 | 0 | 63.9 | 0.190 | 2.752 |

What the comparison shows:

- **The divider was not the problem.** The `%` reducer is one multiply-reduce
  datapath shared by every butterfly, and Vivado infers a divider that reaches
  69-73 MHz with positive slack on every variant. Removing it does not buy a
  timing or energy win; at Fmax it costs 3-18% more energy.
- **Where the win actually is: portability and predictability.** The Barrett
  reducer contains no divide and no `%`, so it does not depend on the tool's
  divider inference staying the same across versions or targets. Its behavior
  is fixed by the constants in the file, which are exhaustively verified over
  all 2^24 inputs. That is the reason the change was made, and it is a
  software-quality argument rather than a measured PPA win.
- **The DSP delta is a subtractor, not a multiplier.** The Barrett variant maps
  the final wide subtract into a DSP48 in V1/V3 (+2 DSP each), which is why
  the DSP column rises while no additional multiplier is inferred.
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
- **SDF artifact.** XSim SDF-annotated gate-level runs show deterministic
  capture mismatches (9-67/256) while static timing closes and the
  unannotated gate-level run passes 256/256. Activity is taken from the
  passing run; the artifact is documented in `REPRODUCE.txt`.

## Reproduce

```bash
git clone <repo> && cd miniproject
python3 model/gen_vectors.py          # 6/6 vs schoolbook
# behavioral sims: see REPRODUCE.txt (includes the exhaustive Barrett TB)
cd synth
./run_all.sh                          # V1..V4 synthesis + P&R + area/timing
./saif_power.sh                       # gate-level activity + SAIF power
cat results/results.csv
```

`run_all.sh` deletes the previous `power_saif.rpt`/`.saif.gz` before rebuilding,
so the CSV can never mix old activity with new area/timing. `saif_power.sh`
regenerates both and refreshes the CSV.

On Ubuntu, if the xsim link step fails:
`export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu`.

## Repository layout

- `model/` - golden model (plain `% 3329` Python) and 26 hex vectors.
- `rtl/` - the design, start at `ntt_top.v`.
- `tb/` - 4 self-checking testbenches; each prints PASS/FAIL with counts.
- `synth/` - one flow: `synth_one.tcl` + `ntt.xdc`; `run_all.sh` builds
  V1..V4; `saif_power.sh` produces the SAIF reports; `collect.py` parses them
  into `results/results.csv`. `reducer_baseline/` holds the divider variant
  used for the reducer comparison.
- `doc/` - `design.md` and `gui_steps.txt`.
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
