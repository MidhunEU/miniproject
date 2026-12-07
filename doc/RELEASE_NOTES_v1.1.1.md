# v1.1.1 — Review fixes to the power flow and the published prose

This release answers an external review of `v1.1.0`. It does not change the design point:
the four variants were re-synthesised and re-measured, and **every published number is
unchanged**. What changed is that the SAIF evidence can no longer pass while silently being
vectorless, and several sentences that had gone stale are now checked by the audit instead of
by eye.

`v1.1.0` is left exactly where it is (`0125422`). Cite `v1.1.1`.

## Power-flow fixes

- **The annotation guard missed the warning it was written for.** `read_saif` reports a
  hierarchy mismatch as `WARNING: [Power 33-395] Could not find -strip_path argument ... in
  net(s)`, and the guard only looked for "no matching"/"not found", so that run passed and
  the report was vectorless power wearing a SAIF filename. The guard now matches Vivado
  2026.1's actual wording — and, independent of the wording, `synth/saif_power.sh` compares
  the SAIF report against the vectorless one and fails if total and dynamic power differ by
  less than 0.002 W, which is what a missing annotation looks like.
- **The SAIF window is checked from both sides.** `v1.1.0` failed a trace that ended before
  `done`; it now also fails when the window runs more than `SAIF_TAIL_NS` (default 300 ns)
  past it, so a design that gets wider cannot quietly fold the 256-address readout sweep into
  "NTT power".
- **`doc/lab/07-saif-power.md` gunzips the archive first** (`gunzip -kf`). For an input it
  cannot read at all, Vivado says nothing — there is no warning to catch — so the archive has
  to be unpacked before `read_saif`. The silent fallback is now documented there, and the
  troubleshooting row was rewritten around it.

## RTL

- **The FSM default branch now clears the handshake.** `v1.1.0` returned an illegal state to
  `S_IDLE` but left `trig`, `done`, `bf_valid` and `sc_mode` at their previous values, so a
  run in progress would have stayed latched alive. The branch now clears all four. The state
  is unreachable in the six-state encoding, so this changes no simulated or measured result —
  the flow was re-run in full to confirm that rather than assert it.

## Corrected claims

- The `v1.0.0` comparison no longer presents the shared INTT multiplier or the `wr_en` load
  port as new: both existed in `v1.0.0`. Only the latched `mode_ct`, the idle-gated `wr_en`
  and the `bf_vld` write enable are new, with LUT deltas of −1323 (V1), −1243 (V2),
  +1028 (V3), −293 (V4).
- The vectorless over-estimate is stated as **21-29 %** throughout (computed from the integer
  mW values, so the 20.5 % case reports 21 % rather than becoming 20 %).
- Slack is quoted as the measured **4.42-5.52 ns**, the LUT multiplier delta as **+785**
  (V4 → V3), and the SDF-annotated readout mismatches are labelled as an earlier build's
  measurement everywhere they appear.
- The pipeline depth is stated honestly: the write enable follows `bf_vld`, but `wa0_2`,
  `wa1_2`, `sc_m2` and the `flush_cnt==3` drain still assume the two-cycle latency.
- `doc/lab/04-ntt-top.md` explains the drain instead of describing it as a round-trip.
- `tools/audit.py` gains checks for the guard wording, the SAIF-vs-vectorless step, the
  per-variant premises, the integer-mW ratio range, the FSM default branch and the pipeline
  wording, plus negative checks that keep the superseded values out of the docs.

## Unchanged numbers (50 MHz target, Zynq-7020, routed)

| Variant | LUT | FF | DSP | BRAM | WNS (ns) | Fmax (MHz) | T (us) | P (SAIF, W) | E (uJ) |
|---|---|---|---|---|---|---|---|---|---|
| V1 Barrett + DSP + BRAM | 13043 | 3397 | 2 | 0.5 | 4.852 | 66.0 | 14.012 | 0.198 | 2.7744 |
| V2 Barrett + LUT mult + BRAM | 13334 | 3430 | 0 | 0.5 | 4.690 | 65.3 | 14.162 | 0.200 | 2.8323 |
| V3 Barrett + DSP + LUT ROM | 14363 | 3427 | 2 | 0.0 | 4.421 | 64.2 | 14.411 | 0.204 | 2.9398 |
| V4 Barrett + LUT mult + LUT ROM | 13578 | 3452 | 0 | 0.0 | 5.516 | 69.0 | 13.398 | 0.201 | 2.6929 |

The divider baseline was rebuilt from the same tree, so its `PROVENANCE.txt` hash covers the
current RTL; its utilization, timing and power are also unchanged (13278/13627/13468/13706
LUTs, 68.7/67.3/66.7/66.8 MHz, 0.198/0.198/0.202/0.202 W).

## Verification

`tools/audit.py` (AUDIT PASS), `synth/check_expected.py` (44/44 cells, 0 drift),
`tools/scrub_reports.py --check` (34 reports carry no hostname or absolute path), and the
testbenches pass on the final RTL: Barrett exhaustive 16,777,216/16,777,216 over the full
24-bit space, `fqmul` 33,310 vectors, butterfly CT+GS, `ntt_top` at 925/1186 cycles, and six
NTT/INTT vector sets.

Not covered by this release: no bitstream, no on-board measurement, and no new SDF-annotated
gate-level run.
