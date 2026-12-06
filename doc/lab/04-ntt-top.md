# Lab 4 — The full NTT

**Time:** ~60 min. **Needs:** Vivado (xsim) or the GUI. **Produces:** 925 cycles
you can point at in a waveform, layer by layer, plus the INTT round trip.

## Why this lab exists

This is the number the whole study revolves around: `T = 925 / Fmax`, and `E = P x
T`. If you cannot account for 925, you cannot defend the energy comparison. The
good news is that 925 is simple arithmetic once you see the FSM: 896 butterfly
issues, a fixed drain per layer, and one extra cycle.

You will also see how a vector gets in: through `wr_en`, not baked into the RAM.

## The cycle budget

```
7 layers x 128 butterflies            = 896
7 layers x 4 drain cycles (S_FLUSH)   =  28
1                                     =   1
                                       -----
                                         925
```

Why 128 butterflies per layer: each layer processes all 256 coefficients in 128
pairs, regardless of `len`. `len` changes which pairs are grouped, not how many
there are. Why 4 drain cycles: the butterfly's results and the parallel two-deep
address/scale-mode registers land 2 cycles after issue, and `flush_cnt == 3`
(4 cycles) leaves 2 cycles of margin before the next layer starts. That margin is
part of the fixed two-cycle assumption in `ntt_top.v`, not something the FSM
derives from the butterfly.

## Prediction

> **Before running:**
>
> (a) How many cycles does the `len = 128` layer take, including its drain? ____
>
> (b) Does `zeta_ptr` change *inside* a block (between butterflies), or once per
> block? ____
>
> (c) How many clock edges does `done` stay high? ____

## Steps

### 1. Run the full-NTT testbench (batch)

```bash
cd <repo>
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
R=$(pwd); W=/tmp/lab4 && mkdir -p $W && cd $W
cp $R/model/vectors/{zeta_rom,ntt_random_in,ntt_random_exp}.hex .

xvlog $R/rtl/barrett.v $R/rtl/fqmul.v $R/rtl/butterfly.v $R/rtl/ntt_top.v $R/tb/tb_ntt_top.v
xelab tb_ntt_top -s tb_ntt_sim
xsim tb_ntt_sim --runall --onfinish quit
```

Expected, in this order:

```
NTT fwd done at 23790000, cycles=925 trig=0
TB_NTT_TOP PASS: 256/256 fwd match, cycles=925
TB_RD_PORT PASS: 256/256 via rd_data
INTT inv done, cycles=1186
TB_INVTT_TOP PASS: 256/256 inv roundtrip match
```

Read the time: **23.79 us** absolute, of which 5.14 us is loading. The testbench
drives `wr_en` for 256 clocks (plus one deassert) = 257 x 20 ns = 5.14 us, then
asserts `start`. The transform is 925 x 20 ns = 18.5 us; the remaining ~0.15 us
is the start/done handshake the testbench waits on. The `cycles` counter reads
925 either way — it only counts while `trig` is high.

This distinction matters: if you quote "23.79 us per NTT" in a report, you are
quoting the testbench's loading strategy, not the design. The design's number is
925 cycles at whatever clock you give it. The testbench now fails the run if
`cycles` is not exactly 925 (forward) or 1186 (INTT round trip), so this number
cannot drift silently.

### 2. Same in the GUI, and step through the layers

1. New project, part `xc7z020clg400-1`. Add the four `rtl/*.v` as design sources,
   `tb/tb_ntt_top.v` as a simulation source, `synth/ntt.xdc` as a constraint (not
   needed for simulation, but keeps the project the same as lab 6).
2. Copy `zeta_rom.hex`, `ntt_random_in.hex`, `ntt_random_exp.hex` into
   `<project>.sim/sim_1/behav/xsim/`. `$readmemh` paths are resolved relative to
   the simulator's working directory; this is the single most common cause of a
   spurious 256/256 FAIL.
3. Set `tb_ntt_top` as the simulation top, **Run Behavioral Simulation**.
4. Add to the wave: `clk`, `rst`, `start`, `done`, `trig`, `cycles`, `wr_en`,
   `wr_addr`, `dut.st`, `dut.len`, `dut.blk`, `dut.t`, `dut.zeta_ptr`.
5. Zoom to `start` rising. Note `trig` goes high with it and `cycles` starts
   counting.
6. Walk the layers: filter or zoom on `dut.len`. You should see `128` for a
   whole layer (128 butterflies), then `64`, `32`, `16`, `8`, `4`, `2`. Within
   `len = 64` there are two blocks (`dut.blk` = 0 then 128), and `zeta_ptr`
   steps once per block — prediction (b).
7. Between layers, `dut.st` goes to `S_FLUSH` and `bf_valid` drops. Count the
   cycles of that gap: it is 4. So one layer is 128 issues + 4 drain = 132
   cycles, which is your prediction (a).
8. At the end: `done` pulses for exactly one cycle (prediction (c)), `trig`
   falls, and `cycles` freezes at 925.
9. For the INTT half of the run (it happens later in the same simulation), watch
   `dut.len` count **up** (2, 4, 8, ... 128) and `zeta_ptr` count **down** from
   127. Then a 256-cycle stretch where `dut.st = S_SCALE`, `bf_a = 0` and
   `bf_z = 3303` — the `128^-1` scale pass, reusing the same butterfly in GS
   mode.

### 3. Confirm the scale constant is the right one

`3303` is `128^-1 mod 3329`, not the `1441` you may have seen in Kyber reference
code. Both are correct in their own domain:

```bash
python3 -c "print(pow(128,-1,3329), (1441*pow(128,-1,3329))%3329 == 1)"
```

`1441 = mont^2 * 128^-1` with `mont = 2^16 mod q`: the reference C implementation
works in the Montgomery domain, this datapath does not. `doc/design.md` records
this as a spec delta, and the round-trip PASS is the proof for *this* choice.

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| `TB_NTT_TOP FAILS=256/256` | hex files not in the sim working directory | copy them into `.../behav/xsim/` |
| `done` never rises | `rst` still high, or `start` too short | TB holds `start` one cycle; check `trig` |
| `cycles` reads 1186 | you are looking at the INTT half of the run | the forward NTT is 925; 1186 is the forward + scale pass |
| `NTT fwd done at ~19250000` | you ran the netlist-mode TB (`NETLIST_SIM`) | behavioral run has the 5.14 us load phase |
| first few coefficients wrong only | vector file mismatch (in vs exp swapped) | both are 256 lines; `_in` is the input |

## Sign-off

- [ ] observed `cycles=925` and the four PASS lines: ______ (date)
- [ ] prediction (a) ____ vs measured ____ (one layer incl. drain)
- [ ] prediction (b) ____ vs measured ____
- [ ] prediction (c) ____ vs measured ____
- [ ] saw `S_SCALE` with `bf_z = 3303`: yes / no

Next: [Lab 5 — All six vectors](05-all-vectors.md)
