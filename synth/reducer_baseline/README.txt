Divider reducer baseline (comparison only)
==========================================
V1..V4 results with a `%` reducer instead of the shift-add Barrett reducer.
They exist so the reducer comparison in the README is measured, not asserted.

Contents:
  barrett_percent.v  - the `%` reducer substituted for rtl/barrett.v
  run_baseline.sh    - rebuilds all four variants from the CURRENT rtl/
  results.csv        - the table produced by synth/collect.py in that tree
  PROVENANCE.txt     - hash of the RTL this was built from (comments stripped)
  V{1..4}/*.rpt      - util / timing / vectorless / SAIF reports per variant

Reproduce
---------
  cd synth && ./reducer_baseline/run_baseline.sh

It copies rtl/, tb/, model/ and the flow scripts into /tmp/ntt_reducer_baseline,
swaps in barrett_percent.v, runs ./run_all.sh and ./saif_power.sh there, then
copies the reports and results.csv back here. synth/results/ is never touched,
so these numbers cannot be confused with the main table.

Why the script exists: the first version of this baseline was measured before
the shared-butterfly refactor and the wr_en load port, so subtracting it from
the current results compared two different designs. The A/B is only meaningful
if both sides are the same RTL, which is what run_baseline.sh guarantees and
what PROVENANCE.txt lets tools/audit.py check.

Rules
-----
  - Never mix these numbers into synth/results/ or the README Results table.
    They belong in the "Reducer comparison" table only.
  - If rtl/barrett.v changes, this baseline does NOT need a rebuild; if
    butterfly.v / fqmul.v / ntt_top.v change, it does.
  - The scratch tree is left behind for inspection; delete it when done.
