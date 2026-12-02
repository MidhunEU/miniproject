# Lab 3 — fqmul and the butterfly

**Time:** ~40 min. **Needs:** Vivado (xsim) or the GUI. **Produces:** the
2-cycle pipeline, the CT/GS mode mux, and one worked example you can point at in
a waveform.

## Why this lab exists

The butterfly is the only datapath in the design, and it has exactly one
multiplier. Everything else — 925 cycles, the FSM, the memory — is scheduling
around this one component. If you can explain the butterfly in the wave window,
you can explain the design.

Two claims to verify, because both are easy to get wrong when describing it:

1. `fqmul` has **2 cycles of latency and 1 result per cycle** — a pipeline, not a
   multi-cycle operation.
2. CT and GS are the **same** `fqmul`; the mode only changes which operand goes
   into it. Vivado elaborates one multiplier for the whole butterfly.

## The arithmetic, before the code

CT (forward): `a' = a + b*z`, `b' = a - b*z` — the multiply is on `b`.
GS (inverse): `a' = a + b`, `b' = (b - a)*z` — the multiply is on `(b - a)`.

So the hardware computes `m_in` (either `b` or `(b-a) mod q`), multiplies it by
`z` through the shared `fqmul`, and then selects `a2`/`b2` from the registered
`a`, `a+b` and `m_out`.

Worked example — **write these down, you will check them in the wave**:

```
z = fqmul(200, 1729) = 200*1729 mod 3329 = 2913
CT(a=100, b=200, z=1729) -> a2 = (100 + 2913) mod 3329 = 3013
                            b2 = (100 - 2913) mod 3329 =  516
GS(a=100, b=200, z=1729) -> a2 = (100 + 200) mod 3329 =  300
                            b2 = ((200-100) * 1729) mod 3329 = 3121
```

## Prediction

> **Before running:**
>
> (a) At the testbench's 10 ns clock, how many nanoseconds between `valid_in`
> and `valid_out`? ____ ns
>
> (b) In CT mode with `a = b = 3328`, does `a + b` overflow a 12-bit signal
> before the mod? ____ (yes/no — think about where the addition happens)

(a) is the pipeline depth. (b) is the corner the testbench labels
"a+b > 4096 (12-bit wrap corner)": 3328 + 3328 = 6656, which does not fit in 12
bits, so the sum must be built in a wider expression and reduced before it is
stored back into 12 bits.

## Steps

### 1. Run both testbenches (batch)

```bash
cd <repo>
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
WORK=/tmp/lab3 && mkdir -p $WORK && cd $WORK
R=<repo>

xvlog $R/rtl/barrett.v $R/rtl/fqmul.v $R/tb/tb_fqmul.v
xelab tb_fqmul -s tb_fqmul_sim
xsim tb_fqmul_sim --runall --onfinish quit
# expected: TB_FQMUL PASS: DSP==LUT on all vectors (33310 checks)

xvlog $R/rtl/barrett.v $R/rtl/fqmul.v $R/rtl/butterfly.v $R/tb/tb_butterfly.v
xelab tb_butterfly -s tb_bf_sim
xsim tb_bf_sim --runall --onfinish quit
# expected: TB_BUTTERFLY PASS: CT+GS match model.py
```

`33310` is not a round number on purpose: 7 directed corners + 3329 x 7 boundary
grid + 10,000 random pairs = 33,310 checks, each against `(a*b) % 3329` in the
testbench.

### 2. Same thing in the GUI, but look at the wave

1. New project, part `xc7z020clg400-1`. Add `barrett.v`, `fqmul.v`,
   `butterfly.v` as design sources and `tb_butterfly.v` as a simulation source.
2. **Flow Navigator -> Simulation -> Run Simulation -> Run Behavioral
   Simulation**. Set `tb_butterfly` as the sim top if asked.
3. In the wave window drag in: `clk`, `rst`, `valid_in`, `mode_ct`, `a`, `b`,
   `z`, `a2`, `b2`, `valid_out`.
4. **Run All**. Find the first transaction and use the cursors at two adjacent
   rising edges of `clk` to measure: `a`/`b` are sampled, then two clocks later
   `a2`/`b2` are stable and `valid_out` is high. That is your prediction (a):
   **20 ns at a 10 ns clock = 2 cycles**.
5. Locate the first CT case with `a=100`, `b=200`, `z=1729` and confirm
   `a2=3013`, `b2=516` (decimal; switch the radix to unsigned decimal in the
   wave window — right-click the signal -> Radix -> Unsigned Decimal).
6. Find `mode_ct = 0` and confirm `a2=300`, `b2=3121` for the same inputs.

### 3. Prove the multiplier is shared, not duplicated

The claim "CT and GS share one multiplier" is a statement about the elaborated
netlist, not about the source layout. Check it:

- In the GUI: after **Open Elaborated Design** (Flow Navigator -> RTL Analysis
  -> Open Elaborated Design), use **Report -> Report Utilization** or search the
  schematic for `u_mul`. There is one `fqmul` instance inside `butterfly`.
- Or after synthesis, `report_utilization` on `butterfly` alone reports **two**
  DSP48s in the `USE_DSP=1` build: one for the 12x12 multiply, and one that
  Vivado absorbs the Barrett final subtract into. Two DSPs, one multiplier.

`tools/audit.py` checks the source-level version of this claim: exactly one
`butterfly #(` instance in `ntt_top.v`, and exactly one `fqmul #(` instance
(`u_mul`) inside `butterfly.v` — the CT and GS paths share it, they do not
instantiate it twice.

### 4. Switch the knob and see it change

Re-elaborate `tb_fqmul` with the other multiplier style. In the GUI:
**Settings -> Simulation -> ...** is the wrong place; the generic is set on the
run, so use the Tcl console:

```tcl
# in a project whose simulation top is tb_fqmul
set_property -name {STEPS.XSIMELAB.ELAB.ARGS.GENERIC} -value {USE_DSP=0} -objects [get_runs sim_1]
```

Both instances in `tb_fqmul` are explicit (`#(.USE_DSP(1))` and `#(.USE_DSP(0))`),
so in this lab you are verifying that **both produce identical results** — which
is what the `DSP==LUT` in the PASS line means. The knob's area effect is lab 6.

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| `TB_FQMUL FAILS=` a few | `barrett.v` not compiled into the sim | it is a dependency; include it |
| `r` stays 0 | `rst` never released, or you ran 1 cycle instead of 3 | run longer; the TB waits 3 clocks |
| latency measures 1 cycle | you measured to `m_out` (internal), not `a2`/`b2` | `valid_out` is the reference |
| `z` shows as 2913 but `a2` looks wrong | radix is hex/signed | switch the wave radix to unsigned decimal |

## Sign-off

- [ ] `TB_FQMUL PASS ... (33310 checks)` observed: ______
- [ ] `TB_BUTTERFLY PASS` observed: ______
- [ ] measured latency: ____ ns = ____ cycles (prediction was ____ ns)
- [ ] saw `a2=3013, b2=516` for CT(100,200,1729): yes / no
- [ ] saw `a2=300, b2=3121` for GS(100,200,1729): yes / no

Next: [Lab 4 — The full NTT](04-ntt-top.md)
