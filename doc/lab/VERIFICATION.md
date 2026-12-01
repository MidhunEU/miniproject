# Verification log

Fill this in yourself, as you work through the labs. It is the only document in
the repo that says "I ran this, on this date, and here is what I saw" — which is
what makes the rest of the repo yours to present.

Rules:

- One row per run. A re-run is a new row; do not overwrite.
- Copy output verbatim, including anything that looks wrong at the time.
- A prediction column you filled in *after* the run is worse than an empty one.
- If something failed and you fixed it, record both — a failure you diagnosed is
  stronger evidence than a clean run.

## Environment

| | |
|---|---|
| Date started | |
| Machine / OS | |
| Vivado version (`vivado -version`) | |
| Commit (`git rev-parse --short HEAD`) | |
| Python | |

## Labs

| Lab | Date | Prediction | Observed | Verdict |
|---|---|---|---|---|
| 1 model | | (a) zeros: ____ | `vectors ok: 6/6`; zeros = ____ | |
| 1 model | | `hand == model` predicted ____ | ____ | |
| 2 Barrett | | (a) ____ % need subtract | `TB_BARRETT PASS 16777216/16777216` | |
| 2 Barrett | | (b) max d0 ≈ ____ q | max d0 = ____ | |
| 2 Barrett | | (c) ever negative? | min d0 = ____ | |
| 3 fqmul | | latency ____ ns | `TB_FQMUL PASS ... 33310 checks` | |
| 3 butterfly | | (b) 12-bit overflow? | `TB_BUTTERFLY PASS` | |
| 3 butterfly | | CT(100,200,1729) = ____ | a2 = ____ b2 = ____ | |
| 4 NTT | | (a) one layer ____ cycles | `cycles=925`; layer = ____ | |
| 4 NTT | | (b) zeta_ptr per ____ | observed: | |
| 4 NTT | | (c) done ____ cycles | observed: | |
| 5 vectors | | (a) inverse ____ cycles | `TB_ALL_VECTORS PASS: 6/6`, cycles=____ | |
| 6 synth V1 | | (a) fewest LUTs: ____ | LUT ____ FF ____ DSP ____ BRAM ____ | |
| 6 synth V2 | | | LUT ____ FF ____ DSP ____ BRAM ____ | |
| 6 synth V3 | | | LUT ____ FF ____ DSP ____ BRAM ____ | |
| 6 synth V4 | | (b) DSP faster/slower: ____ | WNS ____ ns, Fmax ____ MHz | |
| 6 synth | | (c) row: ____ | `LUT as Memory` = ____, `RAMB18` = ____ | |
| 7 power | | (a) vectorless vs SAIF: ____ | V1: ____ W vs ____ W | |
| 7 power | | (b) spread ____ % | spread ____ % | |

## Repo-level checks

| Check | Date | Result |
|---|---|---|
| `python3 tools/audit.py` | | AUDIT PASS / FAIL |
| `python3 synth/check_expected.py` | | PASS / DRIFT / FAIL |
| `python3 tools/plot_results.py` | | wrote `doc/figures/results.png` |
| `python3 tools/scrub_reports.py --check` | | clean |

## Things that went wrong

Keep this section. It is the most convincing part of the log when someone asks
whether you actually ran the flow.

| What happened | What I thought it was | What it actually was |
|---|---|---|
| | | |

## Things worth telling someone

Observations that surprised you, or that a reader should know. For example:
"WNS moved by 0.4 ns between two runs of the same source" is a fact about the
flow, and belongs here.

-

## Optional: the SDF question

If you reproduced the SDF-annotated gate-level simulation (lab 7, step 5), record
what you saw here: corner, mismatch count, which outputs, and whether the
unannotated run still passes. That is the evidence for the claim in
`REPRODUCE.txt`, and without it the claim is only a note.

| Corner | Mismatches | Unannotated run | My conclusion |
|---|---|---|---|
| `--sdftyp` | | 256/256 PASS? | |
| `--sdfmin` | | 256/256 PASS? | |
