# Lab 2 — Barrett reducer, exhaustively

**Time:** ~30 min (the sweep itself is 25 s). **Needs:** Vivado (xsim) or the GUI.
**Produces:** an exhaustive 2^24 check, and the argument for why one subtract is
enough — so you can defend the reducer rather than trusting it.

## Why this lab exists

The design must compute `(a*b) mod 3329` where `a*b` is up to 24 bits. The
obvious Verilog is `p % 3329`, which instantiates a divider. The design instead
uses Barrett reduction with two constant multiplies expanded into shift-add
trees, so there is no divider and no `%` anywhere in the synthesized RTL
(`grep -n '%' rtl/*.v` shows only the testbench's oracle).

Barrett trades a divider for an *estimate* of the quotient. The whole design
rests on one inequality: the estimate is conservative enough that the remainder
never needs more than one conditional subtract. This lab proves that over every
input, not a sample.

## The arithmetic, before the code

```
mu  = floor(2^24 / 3329) = 5039          # 2^12 + 2^10 - 2^6 - 2^4 - 1
q1  = p >> 10                            # floor(p / 2^10)
q2  = q1 * mu                            # shift-add tree, no multiplier
q3  = q2 >> 14                           # ~ p / 3329, rounded down
d0  = p - q3 * 3329                      # 3329 = 2^11 + 2^10 + 2^8 + 1
r   = (d0 >= 3329) ? d0 - 3329 : d0      # one conditional subtract
```

Because `q3` is a floor of an estimate, `d0` can be up to (but not including)
`2q` means "one subtract". `d0` is never negative for a valid 24-bit input.

## Prediction

> **Before running the sweep, write down:**
>
> (a) Of the 16,777,216 inputs, roughly what fraction do you expect to need the
> final conditional subtract? ____ %
>
> (b) What is the largest `d0` you expect, in units of `q`? ____
>
> (c) Is `d0` ever negative? ____

Then the sweep tells you. (b) and (c) are the interesting ones: they are what
"one subtract is enough" actually means.

## Steps

### 1. Run the exhaustive testbench (batch)

```bash
cd <repo>
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu      # if xsim fails to link
WORK=/tmp/lab2 && mkdir -p $WORK && cd $WORK
xvlog <repo>/rtl/barrett.v <repo>/tb/tb_barrett.v
xelab tb_barrett -s tb_barrett_sim
xsim tb_barrett_sim --runall --onfinish quit
```

Expected, after about 25 s:

```
TB_BARRETT PASS: exhaustive 16777216/16777216 24-bit values
```

Read `tb/tb_barrett.v`: the loop is `for (i = 0; i <= PMAX; i = i + 1)`, one
input per nanosecond, and `exp = i % Q` is the oracle. The `#1` settle exists
because the DUT is combinational. A fast smoke version exists:
`xvlog -d BARRETT_FAST ...` sweeps 200,000 inputs in a second.

### 2. Or do it in the GUI

1. New project, part `xc7z020clg400-1`, RTL project, no board needed.
2. **Add Sources** -> Add or create design sources -> `rtl/barrett.v`.
   **Add Sources** -> Add or create simulation sources -> `tb/tb_barrett.v`.
3. In the Sources pane, right-click `tb_barrett` -> **Set as Top** (simulation
   only; the design top stays `barrett`).
4. **Flow Navigator -> Simulation -> Run Simulation -> Run Behavioral
   Simulation**. Wait ~25 s.
5. The Tcl console shows the PASS line. In the wave window, `p` and `r` sweep;
   `r` is the reduced value.

No hex files are needed for this lab.

### 3. Verify the bound yourself

The testbench proves `r == p % q`. It does not, by itself, show *why* one
subtract is enough. Check the residual directly:

```bash
cd <repo>
python3 - <<'PY'
import numpy as np
p = np.arange(1 << 24, dtype=np.int64)
q1 = p >> 10
q2 = q1 * 5039
q3 = q2 >> 14
d0 = p - q3 * 3329
print("min d0 =", int(d0.min()), " max d0 =", int(d0.max()), " 2q =", 2 * 3329)
print("needs subtract:", int((d0 >= 3329).sum()), "of", p.size)
PY
```

Expected shape of the answer: `min d0 = 0`, `max d0 = 6652`, `2q = 6658`,
`needs subtract: 8589656 of 16777216`.

That is the whole safety argument: `0 <= d0 <= 6652 < 2*3329`, so one subtract
always lands in `[0, q)`. Note how tight it is — 6652 is only 6 below 2q, which
is why the constants cannot be rounded or the shift widths narrowed casually.

### 4. Read the RTL against the arithmetic

`rtl/barrett.v` should read exactly like the block above. Check these lines:

- `q1 = p[23:10]` — a slice, i.e. `>> 10`.
- `q2 = (q1 << 12) + (q1 << 10) - (q1 << 6) - (q1 << 4) - q1` — that is
  `q1 * 5039`, expanded.
- `q3 = q2[26:14]` — `>> 14`.
- `q3q = (q3 << 11) + (q3 << 10) + (q3 << 8) + q3` — that is `q3 * 3329`.
- one `d0 >= QW ? d0 - QW : d0`.

`tools/audit.py` re-checks all of this (the expansions, the exhaustive bound,
and that no `%` or `/` survives in the file), so a future edit cannot quietly
break the argument.

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| `TB_BARRETT FAILS=n/...` with small `n` | constants changed | restore `rtl/barrett.v`; `audit.py` will say which expansion is wrong |
| Sim finishes in 1 s with `200001/...` | `BARRETT_FAST` was defined somewhere | recompile without `-d BARRETT_FAST` |
| GUI run says "no simulation top" | `tb_barrett` not set as sim top | right-click -> Set as Top (simulation) |
| `max d0` much larger than 6658 | you used `>> 13` or a different `mu` | re-derive: `mu = floor(2^24/3329)` |

## Sign-off

- [ ] `TB_BARRETT PASS` observed: ______ (date)
- [ ] prediction (a) ____ % vs measured 51.2 %
- [ ] prediction (b) ____ q vs measured 1.998 q
- [ ] checked `min d0`, `max d0` myself: ______ / ______

Next: [Lab 3 — fqmul and the butterfly](03-fqmul-butterfly.md)
