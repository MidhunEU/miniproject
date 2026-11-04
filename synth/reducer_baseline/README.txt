Divider reducer baseline (comparison only)
==========================================
These are the V1..V4 results with a `%` reducer, kept so the reducer
comparison in the README is reproducible rather than just a claim.

Contents:
  barrett_percent.v  - the `%` reducer used for these results
  results.csv        - the table produced by synth/collect.py
  V{1..4}/*.rpt      - util/timing/power reports for each variant

To reproduce:
  1. cp synth/reducer_baseline/barrett_percent.v rtl/barrett.v
  2. cd synth && ./run_all.sh && ./saif_power.sh
  3. python3 collect.py
  Then restore the shift-add rtl/barrett.v.

This baseline is not the current design. Never mix these numbers with
synth/results/V{1..4}/.
