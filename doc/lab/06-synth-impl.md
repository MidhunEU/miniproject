# Lab 6 — Synthesis and implementation, in the GUI

**Time:** ~90 min for all four variants (each is a few minutes of tool time).
**Needs:** Vivado, part `xc7z020clg400-1`. **Produces:** the area and timing table
from your own runs, and the ability to read the three reports that matter.

## Why this lab exists

Everything up to here was simulation. This lab is where the tools' numbers — the
ones in `README.md` — come from, and where you learn to answer "why is this LUT
count what it is" instead of reading it off a table.

You will build the same design four times, changing exactly two things:

| Variant | Multiplier | Zeta ROM | `USE_DSP` | Verilog defines |
|---|---|---|---|---|
| V1 | DSP48 | one RAMB18 | 1 | `RAM_INIT ROM_BRAM` |
| V2 | LUTs | one RAMB18 | 0 | `RAM_INIT ROM_BRAM` |
| V3 | DSP48 | LUT logic | 1 | `RAM_INIT` |
| V4 | LUTs | LUT logic | 0 | `RAM_INIT` |

`USE_DSP` is a Verilog **parameter** on `ntt_top`/`butterfly`/`fqmul`, so it is
set as a synthesis generic. `RAM_INIT` and `ROM_BRAM` are **defines** that
`ntt_top.v` tests with `` `ifdef ``, so they are set as Verilog macros. Getting
this distinction wrong is the most common way to build the same variant twice and
think the knob did nothing.

## Prediction

> **Before the first build:**
>
> (a) Which variant will use the fewest LUTs? ____
>
> (b) The DSP variant replaces ~20 LUTs of multiplier logic with a DSP48. Will it
> end up faster, slower, or the same as the LUT variant at the same 50 MHz
> constraint? ____
>
> (c) Which utilization row tells you the ROM did **not** become LUTRAM? ____

## Steps

### 1. Project setup (once)

1. **Vivado -> New Project -> RTL Project**, no sources, name `ntt_v1` (make one
   project per variant; re-using one project and switching knobs works too, but
   four projects give you four unambiguous screenshots).
2. Part: `xc7z020clg400-1`.
3. **Add Sources -> Add or create design sources**: `rtl/barrett.v`,
   `rtl/fqmul.v`, `rtl/butterfly.v`, `rtl/ntt_top.v`. Top must be `ntt_top`.
4. **Add Sources -> Add or create constraints**: `synth/ntt.xdc`. It contains one
   line, the 50 MHz clock. There are no pin assignments: this is an estimate flow,
   not a board build.
5. Copy the memory init files into the synthesis run directory:

   ```bash
   P=<project dir>
   cp model/vectors/zeta_rom.hex      $P/ntt_v1.runs/synth_1/
   cp model/vectors/ntt_random_in.hex $P/ntt_v1.runs/synth_1/ram_init.hex
   ```

   Both names matter: `ntt_top.v` does `$readmemh("zeta_rom.hex", rom)` and
   `$readmemh("ram_init.hex", ram)`, and `$readmemh` resolves relative to the
   process working directory, which for synthesis is the run directory. The batch
   flow does exactly these two copies in `synth/synth_one.tcl`.

### 2. Set the knobs on the run

The GUI's Synthesis Settings dialog has fields for macros and generics in some
versions and not others, so use the Tcl console — it is the same command the
checked-in flow runs, and it always works:

```tcl
# V1
set_property -name {STEPS.SYNTH_DESIGN.ARGS.GENERIC}         -value {USE_DSP=1}        -objects [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.VERILOG_DEFINE} -value {RAM_INIT ROM_BRAM}  -objects [get_runs synth_1]
```

For the other variants change two words:

```tcl
# V2: LUT multiplier, BRAM ROM
set_property -name {STEPS.SYNTH_DESIGN.ARGS.GENERIC}         -value {USE_DSP=0}        -objects [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.VERILOG_DEFINE} -value {RAM_INIT ROM_BRAM}  -objects [get_runs synth_1]

# V3: DSP multiplier, LUT-logic ROM   (note: ROM_BRAM removed)
set_property -name {STEPS.SYNTH_DESIGN.ARGS.GENERIC}         -value {USE_DSP=1}        -objects [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.VERILOG_DEFINE} -value {RAM_INIT}           -objects [get_runs synth_1]

# V4: LUT multiplier, LUT-logic ROM
set_property -name {STEPS.SYNTH_DESIGN.ARGS.GENERIC}         -value {USE_DSP=0}        -objects [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.VERILOG_DEFINE} -value {RAM_INIT}           -objects [get_runs synth_1]
```

### 3. Build and look

Either use the Flow Navigator (**Run Synthesis**, then **Run Implementation**)
or, from the Tcl console:

```tcl
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
launch_runs impl_1 -jobs 4
wait_on_run impl_1
open_run impl_1
report_utilization      -file util.rpt
report_timing_summary   -file timing.rpt -max_paths 3
report_drc              -file drc.rpt
report_power            -file power.rpt
```

In the GUI the same reports are **Open Implemented Design -> Reports -> Report
Utilization / Report Timing Summary / Report DRC / Report Power**, and each opens
in a window you can screenshot for your talk.

### 4. Read the three reports properly

**Utilization** — three sub-tables matter, not the whole page:

- *Slice Logic*: `Slice LUTs` is the headline number. `LUT as Logic` is
  combinational logic; **`LUT as Memory` must be 0 here** — if it were non-zero,
  something became LUTRAM. The zeta ROM does not, in any variant (prediction c).
- *Memory*: `Block RAM Tile` is `0.5` for V1/V2 and `0` for V3/V4; the
  `RAMB18` row is `1` and `0` respectively. One 18 Kb block holds the 128 x 12
  ROM with room to spare.
- *DSP*: `DSPs` is `2` for V1/V3, `0` for V2/V4. Two, not one, because in the DSP
  variants Vivado also absorbs the Barrett final subtract into a DSP48 — the count
  is not the number of multipliers.

**Timing Summary** — read `WNS` for clock `clk`, and check `WHS` is positive and
`TNS` is 0. Then:

```
Fmax = 1000 / (20 ns - WNS)
```

WNS 4.852 ns gives 66.0 MHz. A positive WNS means the design closes at the 50 MHz
the constraint asks for; it does **not** mean the design runs at 66 MHz on a
board without being re-constrained.

**DRC** — expect **8 checks, not zero** (`doc/drc_routed.rpt` is the checked-in
report for V1). Read them in two groups:

- `NSTD-1` and `UCIO-1`, *Critical Warning*, one each: all 79 logical ports have
  neither an IOSTANDARD nor a LOC. Vivado says plainly that the design "will
  fail to generate a bitstream" in this state. That is deliberate here —
  `synth/ntt.xdc` has one clock line and no pins — and it is exactly the first
  job of the board phase, not a defect in the datapath.
- `DPIP-1` (x3), `DPOP-1`, `DPOP-2`: pipelining hints for the DSP48s (input and
  output registers). They are suggestions; the design meets 50 MHz without them.
  `ZPS7-1` warns that a Zynq part usually wants a PS7 block — true, and out of
  scope until the board wrapper exists.

So: 0 errors, 2 critical warnings that block bitstream, 6 informational warnings.
If you get a different set, compare against `doc/drc_routed.rpt` before assuming
you broke something.

### 5. Compare with the checked-in table

Your numbers should land near these (same part, same tool version):

| Variant | LUT | FF | DSP | BRAM | WNS (ns) | Fmax (MHz) |
|---|---|---|---|---|---|---|
| V1 | 13043 | 3397 | 2 | 0.5 | 4.852 | 66.0 |
| V2 | 13334 | 3430 | 0 | 0.5 | 4.690 | 65.3 |
| V3 | 14363 | 3427 | 2 | 0.0 | 4.421 | 64.2 |
| V4 | 13578 | 3452 | 0 | 0.0 | 5.516 | 69.0 |

They will not match to the last digit. Placement is seeded but not
variance-controlled: expect a few percent on LUTs and a few tenths of a nanosecond
on WNS. That is normal and it is why the repo ships a tolerance check:

```bash
cp <your results as CSV rows> synth/results/results.csv   # or use the batch flow
python3 synth/check_expected.py
```

It prints PASS / DRIFT / FAIL per cell (LUT and FF ±3 %, WNS ±0.3 ns, power
±5 mW) and only FAILs when you are outside those.

### 6. Answer your predictions with the data

- Fewest LUTs: **V1** (13,043). Putting the zeta ROM in a RAMB18 costs fewer
  LUTs than letting it constant-fold into logic on this build.
- DSP vs LUT multiplier at fixed 50 MHz: the answer is not one-directional.
  V1 vs V2 is 66.0 vs 65.3 MHz (DSP slightly ahead), while V3 vs V4 is 64.2 vs
  69.0 MHz (LUT multiplier ahead). Read the critical paths and it is obvious why
  the two pairs disagree: in V1/V3 the worst path is
  `u_bf/u_mul/g_dsp.p1_reg -> g_dsp.r_reg`, i.e. the Barrett reduce; in V2/V4 it
  is `wa0_2_reg -> ram_reg`, i.e. the coefficient RAM write mux. The DSP versions
  are limited by the reducer, the LUT versions by the register file, so the knob
  trades one critical path for another instead of removing either.
- The ROM: `LUT as Memory = 0` in every variant, `RAMB18` = 1 only for V1/V2. So
  "no BRAM" does not mean "LUTRAM" — the read-only ROM constant-folds into LUT
  logic, and how many LUTs that costs is not stable build to build (this build:
  +1320 LUTs for V1 -> V3, +244 for V2 -> V4). That is why the memory knob is
  reported as measured here and not as a general rule.

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| all four variants have identical LUT/DSP counts | defines/generic not applied to the run | re-check the two `set_property` lines; `reset_run` before launching |
| `DSPs = 0` in V1/V3 | `USE_DSP` set on the project, not on `synth_1` | set it with `-objects [get_runs synth_1]` |
| `Block RAM Tile = 0` in V1/V2 | `ROM_BRAM` not passed | it is a *define*, not a generic |
| `$readmemh` warning, RAM all X in a later netlist sim | `ram_init.hex` missing from the run dir | copy `ntt_random_in.hex` there as `ram_init.hex` |
| WNS hugely different (e.g. negative) | wrong part, or no clock constraint | check `synth/ntt.xdc` is in the project |

## Sign-off

- [ ] built all four variants myself: ______ (date)
- [ ] my V1 LUT/FF/DSP/BRAM/WNS: ____ / ____ / ____ / ____ / ____
- [ ] `check_expected.py` result: PASS / DRIFT / FAIL
- [ ] prediction (a) ____ (b) ____ (c) ____

Next: [Lab 7 — SAIF power](07-saif-power.md)
