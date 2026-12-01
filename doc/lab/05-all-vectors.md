# Lab 5 — All six vectors

**Time:** ~30 min (the run is 10 s). **Needs:** Vivado (xsim) or the GUI.
**Produces:** forward + inverse round trip on six deliberately different inputs,
loaded the same way a board would load them.

## Why this lab exists

Lab 4 proves one random vector. One vector can hide a lot: a bug in the zeta
index for the last block, an off-by-one in the scale pass, or an overflow corner
that random data never hits. The six cases are chosen for corners:

| Case | Why it is here |
|---|---|
| `random` | the general case |
| `all_max` | every coefficient 3328 — maximal values, all butterflies saturated |
| `impulse_0` / `impulse_128` | single non-zero coefficient; shows how twiddles spread energy |
| `ramp` | distinct values in every position, so a permutation bug shows as a value swap |
| `sparse_alt` | alternating 1 / 3328 — checks the sign flips of the negacyclic wrap |

Each case runs three checks: forward NTT against the model, the readout port
against the same model, and an inverse transform that must return the original
input.

## Prediction

> **Before running:**
>
> (a) The inverse pass includes a 256-cycle scale pass on top of the 7 layers.
> If forward is 925 cycles, what do you expect the inverse to cost? ____
>
> (b) Which case do you expect to fail first if the scale constant were wrong by
> a factor? ____ (all of them? some? none?)

## Steps

### 1. Run it (batch)

```bash
cd <repo>
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
R=$(pwd); W=/tmp/lab5 && mkdir -p $W && cd $W
cp $R/model/vectors/*.hex .            # this TB needs all 26

xvlog $R/rtl/barrett.v $R/rtl/fqmul.v $R/rtl/butterfly.v $R/rtl/ntt_top.v \
      $R/tb/tb_ntt_all_vectors.v
xelab tb_ntt_all_vectors -s tb_all_sim
xsim tb_all_sim --runall --onfinish quit
```

Expected (about 10 s):

```
CASE PASS [random]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
CASE PASS [all_max]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
CASE PASS [impulse_0]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
CASE PASS [impulse_128]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
CASE PASS [ramp]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
CASE PASS [sparse_alt]: 256/256 fwd, port, inv roundtrip match (cycles=1186)
TB_ALL_VECTORS PASS: 6/6 cases matched fwd + inv roundtrip
```

`cycles=1186` is your prediction (a): the printout is the *inverse* pass, because
that is the last transform the case ran. 925 forward + 256 scale + 4 flush + 1 =
1186. (The forward count is the one used in `E = P x T`; the inverse number is
here only so you can account for it.)

### 2. In the GUI

1. New project, part `xc7z020clg400-1`; add the four `rtl/*.v` and
   `tb/tb_ntt_all_vectors.v`; set the TB as the simulation top.
2. Copy **all** `.hex` files from `model/vectors/` into
   `<project>.sim/sim_1/behav/xsim/`. This TB reads 12 of them by name
   (`ntt_<case>_in.hex`, `ntt_<case>_exp.hex`) plus `zeta_rom.hex`.
3. **Run Behavioral Simulation**. Six PASS lines, then the summary.
4. Break the experiment on purpose, in a scratch copy: change `3303` in
   `rtl/ntt_top.v` to `3302`, re-run, and watch every case fail on the inverse
   check only. That is what prediction (b) is about: the forward NTT does not use
   the scale constant at all, so a broken scale fails *all* cases, but only in the
   round trip. Revert the file afterwards (`git checkout rtl/ntt_top.v`).

Doing this once is worth more than reading about it: it shows that the PASS set
is sensitive to exactly one thing, which is the thing you are asserting.

### 3. What this does and does not prove

- Proves: the datapath matches the model on six structurally different inputs,
  through both the internal RAM and the readout port, in both directions.
- Proves: the loader (`wr_en`) writes every coefficient correctly — the vectors
  are loaded the same way, so a broken write port would fail all six.
- Does not prove: anything about other moduli, other lengths, or ML-KEM's
  basemul/keygen layers. Those are out of scope (`doc/design.md`, spec deltas).

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| `CASE FAIL ... inv_fails=256` only | scale constant wrong | restore `3303` |
| `CASE FAIL ... fwd_fails=n` with n small | a hex file is stale | re-run `model/gen_vectors.py` |
| `$readmemh: file not found` | not all hex copied | copy `model/vectors/*.hex` |
| all cases fail at fwd | zeta ROM contents differ | re-copy `zeta_rom.hex`; check `git status` |
| `TIMEOUT` | run was interrupted in the GUI | re-run; the TB has a 12 ms watchdog |

## Sign-off

- [ ] `TB_ALL_VECTORS PASS: 6/6` observed: ______ (date)
- [ ] prediction (a) ____ vs measured 1186
- [ ] deliberately broke the scale constant and saw all six fail: yes / no

Next: [Lab 6 — Synthesis and implementation](06-synth-impl.md)
