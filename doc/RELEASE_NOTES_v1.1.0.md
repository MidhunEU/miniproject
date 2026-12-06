# v1.1.0 — Corrected RTL interfaces, every number re-measured

This release fixes three latent interface bugs in the NTT engine's control path plus two
correctness hardening items, then **regenerates every measured number in the repository from
the fixed RTL** — synthesis, timing, power and energy — so the published tables and the
shipped Verilog can no longer drift apart.

`v1.0.0` is left in place as the as-published snapshot. If you cite numbers, cite `v1.1.0`.

## RTL fixes

- **`mode_ct` is latched at `START`** (`rtl/ntt_top.v`). Previously the forward/inverse
  select was sampled live in every layer and inside the layer-advance logic, so toggling it
  mid-transform corrupted the schedule. It is now captured into `mode_r` on `start` and the
  run owns that value until `done`.
- **External writes are honoured only while idle.** `wr_en` was previously accepted between
  butterfly writes, meaning a runtime load asserted during a transform could land in RAM
  mid-layer and overwrite live coefficients. The port now requires `st == S_IDLE`.
- **Writeback follows the butterfly's own valid.** The RAM write was triggered by a
  hardcoded two-deep shift register (`wv1`/`wv2`) rather than the butterfly's `valid_out`.
  `bf_vld` now drives the write, so the write enable moves with the datapath instead of being
  counted separately. The `wa0_2`/`wa1_2`/`sc_m2` address and scale-mode alignment and the
  four-cycle `flush_cnt` drain still assume the current two-cycle butterfly latency;
  `butterfly.v`'s own `valid_out` is itself a fixed two-stage `v_d2`.
- **13-bit butterfly sum** (`rtl/butterfly.v`). `a + b` is computed in an explicit 13-bit
  wire (3328 + 3328 = 6656 does not fit in 12 bits) before the conditional subtract.
- **`Q = 3329` guard** (`rtl/barrett.v`). The shift decomposition, `mu` and all bit widths
  are specialised for `q = 3329`; any other value now refuses to elaborate in simulation
  instead of quietly returning wrong products. Synthesis ignores the guard.
- **FSM default branch.** The 3-bit state encoding covers six states; an illegal state now
  returns to `S_IDLE` rather than hanging.

All three bugs were latent — every NTT/INTT test vector passed before this release — so
functional results are unchanged. What changed is that the interface now behaves the way the
documentation says it does.

## Measurement integrity

- `tb/tb_ntt_top.v` asserts the published cycle counts (**925** forward, **1186** INTT)
  rather than only printing them, and `tb/tb_ntt_all_vectors.v` checks the cycle count per
  test case.
- `synth/saif_power.sh` now **refuses to annotate activity from a truncated trace**: it
  parses the measured `done` time out of the gate-level log and fails if it is not strictly
  inside the SAIF window (`SAIF_WINDOW_NS`, default 19500). It also fails the variant on a
  simulation error, on a missing `PASS: 256/256` line, and on `read_saif` warnings that mean
  the hierarchy did not match — a silent fallback to default activity would otherwise
  produce a vectorless report wearing a SAIF filename.
- `synth/collect.py` documents that 925 cycles is asserted by the testbench, not assumed;
  `synth/compare_reducers.py` prints `n/a` for columns that have no SAIF run yet instead of
  `0.0`; `synth/run_all.sh` creates `results/<V>/` before Vivado opens its log;
  `tools/scrub_reports.py` also strips scratch paths.
- Testbench stimulus moved to nonblocking assignments, removing a race in the load sequence.

## Regenerated results (50 MHz target, Zynq-7020, routed)

| Variant | LUT | FF | DSP | BRAM | WNS (ns) | Fmax (MHz) | T (us) | P (SAIF, W) | E (uJ) |
|---|---|---|---|---|---|---|---|---|---|
| V1 Barrett + DSP + BRAM | 13043 | 3397 | 2 | 0.5 | 4.852 | 66.0 | 14.012 | 0.198 | 2.7744 |
| V2 Barrett + LUT mult + BRAM | 13334 | 3430 | 0 | 0.5 | 4.690 | 65.3 | 14.162 | 0.200 | 2.8323 |
| V3 Barrett + DSP + LUT ROM | 14363 | 3427 | 2 | 0.0 | 4.421 | 64.2 | 14.411 | 0.204 | 2.9398 |
| V4 Barrett + LUT mult + LUT ROM | 13578 | 3452 | 0 | 0.0 | 5.516 | 69.0 | 13.398 | 0.201 | 2.6929 |

The divider-based baseline in `synth/reducer_baseline/` was rebuilt from the same RTL
revision, and its `PROVENANCE.txt` hash now covers the fixed sources, so the two flows are
comparable:

| Variant | LUT | DSP | Fmax (MHz) | P (SAIF, W) | E (uJ) |
|---|---|---|---|---|---|
| V1 | 13278 | 1 | 68.7 | 0.198 | 2.6656 |
| V2 | 13627 | 0 | 67.3 | 0.198 | 2.7233 |
| V3 | 13468 | 1 | 66.7 | 0.202 | 2.8003 |
| V4 | 13706 | 0 | 66.8 | 0.202 | 2.7953 |

All four builds close timing at 50 MHz; SAIF power spans 0.198-0.204 W (3% spread) with
0.106 W static.

## One finding changed

The LUT-inferred zeta ROM is **not reproducible build to build**. V3 and V4 differ only in
`USE_DSP`, yet the DSP build is ~785 LUTs *larger*, and the LUT counts moved by up to ~1300
between revisions for blocks that were not edited. The earlier "fewer LUTs beats fewer DSPs"
area story is therefore withdrawn: the Results section now reports the clean BRAM-pair A/B
(V1<->V2, where the DSP multiply saves ~291 LUTs) and states explicitly that the LUT-ROM
knob cannot carry a ranking. `doc/lab/06-synth-impl.md` lists the per-variant critical paths
instead.

## Documentation

`README.md`, `REPRODUCE.txt`, `doc/design.md`, `doc/lab/03,04,06,07` and
`doc/talk_outline.md` were rewritten against the new numbers, the readout-path measurement
was re-taken (**29.3 ns**, 4.9 ns logic / 24.4 ns routing, unconstrained mux), and the
exhaustive-reducer comment was corrected to 3329^2 = 11,082,241 products.

## Verification

`tools/audit.py` (AUDIT PASS — results.csv, README and REPRODUCE agree with the raw reports),
`synth/check_expected.py` (44/44), `tools/scrub_reports.py --check` (34 files clean), and all
five testbenches pass: Barrett exhaustive 16,777,216/16,777,216 over the full 24-bit space,
`fqmul` 33,310 vectors, butterfly CT+GS, `ntt_top` at 925/1186 cycles, and six NTT/INTT
vector sets.

Not covered by this release: no bitstream, no on-board measurement, and the SDF-annotated
gate-level run was not repeated (its 9-67/256 readout mismatches are a property of the
unconstrained readout mux and are labelled as an earlier build's measurement).
