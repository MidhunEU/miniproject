# Reproduction labs

Seven labs that take this repository from "checked-in results" to "you produced
these results". They are written so you can work alone, in order, with no help
from whoever built it: every lab says what to click, what to type, what number
you should see, and what to do when you see something else.

Time: 4-6 hours total, spread over any number of sittings. Labs 1-5 are
simulation (fast, no synthesis), lab 6 is synthesis and implementation, lab 7 is
power. Do them in order the first time; afterwards any single lab stands alone.

## The rule that makes this worth doing

**Write your prediction before you press Run.** Each lab has a prediction box.
Filling it in after the fact is worthless — the whole exercise is noticing when
your mental model and the tool disagree, and fixing the model. A lab where every
prediction was right first time is a lab you already understood; a lab where one
was wrong is a lab you learned something from. Both are fine, but the box has to
be filled by you, before.

## What you need

- Vivado 2026.1 (any recent version works; report layouts may differ slightly).
- Python 3.
- The repo, unmodified at first. If you change a file, commit it separately so
  you can tell your change from the baseline.

Environment, once per shell (Linux):

```bash
export PATH=/path/to/Vivado/2026.1/bin:$PATH
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu   # only if xsim fails to link
```

## Ground rules

- **Never edit a report, a CSV, or a vector to make a check pass.** If a number
  is wrong, the interesting question is why.
- Numbers move. Placement and routing are seeded but not variance-controlled, so
  a re-run of lab 6 will land a few percent from the committed values. That is
  what `synth/check_expected.py` is for; it defines "same answer".
- If a lab's expected output does not appear, read the lab's "If that did not
  happen" table before searching the whole web. It lists the causes that
  actually occur here.

## The labs

| # | Lab | Time | Produces |
|---|---|---|---|
| 1 | [The model and the vectors](01-model.md) | 40 min | why the golden model is the reference, and a 10-line NTT you wrote |
| 2 | [Barrett reducer, exhaustively](02-barrett.md) | 30 min | the 2^24 sweep and the argument behind it |
| 3 | [fqmul and the butterfly](03-fqmul-butterfly.md) | 40 min | the 2-cycle pipeline and CT/GS sharing one multiplier |
| 4 | [The full NTT](04-ntt-top.md) | 60 min | 925 cycles, layer by layer, in the waveform |
| 5 | [All six vectors](05-all-vectors.md) | 30 min | forward + inverse round trip on every case |
| 6 | [Synthesis and implementation](06-synth-impl.md) | 90 min | the four variants' area and timing, by hand |
| 7 | [SAIF power](07-saif-power.md) | 60 min | activity-annotated power and why vectorless over-estimates |

Then: fill in [VERIFICATION.md](VERIFICATION.md) with what you actually
observed, and read [../talk_outline.md](../talk_outline.md) for how to present
it in ten minutes.

## Repo-level checks you should run at least once

```bash
python3 tools/audit.py            # every published number re-derived from reports
python3 synth/check_expected.py   # is my build the same answer as the baseline?
```

`audit.py` is the one to run before you show anyone the repo: it fails if a
report, a CSV and the README disagree. `check_expected.py` is the one to run
after your own lab-6 build.

## What this course does not cover

The board. Nothing here programs an FPGA, and `synth/ntt.xdc` deliberately has no
pin assignments. Hardware measurement is the next phase; this course ends when
the tool's numbers are yours to explain.
