# Design

## Parameters

| Item | Value |
|---|---|
| Scheme | ML-KEM / Kyber NTT (incomplete, 7 layers) |
| Modulus | q = 3329 |
| Polynomial length | n = 256 |
| Coefficient width | 12 bits (0 .. 3328) |
| Target | xc7z020clg400-1, 50 MHz constraint |
| Tool | Vivado 2026.1 |

## Block diagram

```mermaid
flowchart LR
    RAM["Coefficient RAM<br/>256 x 12<br/>2 read / 2 write<br/>(registers on 7-series)"]
    ROM["Zeta ROM<br/>128 x 12<br/>RAMB18 or LUT logic"]
    BF["Butterfly<br/>CT / GS<br/>one shared fqmul"]
    MUL["fqmul<br/>2-stage pipeline<br/>12x12 mult + Barrett"]
    FSM["FSM<br/>7 layers<br/>+ INTT scale pass"]
    RD["Readout port<br/>rd_addr / rd_data"]
    RAM <--> BF
    ROM --> BF
    BF --- MUL
    FSM --> BF
    FSM --> RAM
    RAM --> RD
```

The original write-up's figures are kept alongside:
`ntt_block_diagram.png` (datapath overview) and `ntt_flowchart.png` (FSM flow).

![Block diagram](ntt_block_diagram.png)

![FSM flowchart](ntt_flowchart.png)

## Datapath

- CT forward: `a' = a + b*z`, `b' = a - b*z` (mod q).
- GS inverse: `a' = a + b`, `b' = (b - a)*z` (mod q).
- `fqmul` is 2-stage: product register, then shift-add Barrett reduction.
- `mode_ct` is sampled at `start` and latched into `mode_r` for the whole run,
  so a mid-transform change cannot flip the layer schedule or the zeta
  direction. The RAM write enable is driven by the butterfly's own `valid_out`
  (`bf_vld`), so it moves with the datapath; the `wa0_2`/`wa1_2`/`sc_m2` address
  and scale-mode alignment and the four-cycle `flush_cnt` drain still assume the
  current two-cycle butterfly latency.
- One butterfly is issued per cycle; the 2-stage latency is absorbed by the
  writeback pipeline. Forward NTT = 925 cycles = 896 butterfly issues
  (7 layers x 128) + 7 x 4 drain cycles + 1.
- INTT runs the 7 GS layers, then a 256-cycle scale pass by `128^-1`.

## Memory

- Coefficient RAM: 256 x 12, in-place, 2 read + 2 write ports. On 7-series
  this maps to registers (Vivado Synth 8-4767); it is not a BRAM/LUTRAM. The
  external `wr_en`/`wr_addr`/`wr_data` port is honoured only while `S_IDLE`;
  a write asserted during a transform is ignored instead of landing between
  layers. Inputs therefore load first, then `start` is asserted.
- Zeta ROM: 128 x 12, single read port, contents fixed at elaboration. The
  memory knob puts it in one RAMB18 (V1, V2) or, with the BRAM hint removed,
  lets Vivado constant-fold it into a LUT network (V3, V4). It is never
  written, so it is never inferred as LUTRAM: `util.rpt` reports
  `LUT as Memory = 0` in all four variants. V3/V4 are LUT logic, not
  distributed RAM.

## Readout port

`rd_data` is `ram[rd_addr]`: a 256:1 mux from an input pin to an output pin,
with no clock in the path and therefore no timing constraint. Measured on the
routed V1 design: **29.3 ns at the slow corner** (4.9 ns logic, 24.4 ns
routing, slack infinite); the report is checked in as `doc/readout_path.rpt`.

Three consequences, all of them load-bearing:

- A gate-level testbench must wait longer than the measured 29.3 ns path
  between changing `rd_addr` and sampling `rd_data`. `tb/tb_ntt_top.v` waits 25 ns in netlist
  mode, which is why SDF-annotated runs captured the previous address's value
  on 9-67 of 256 outputs (an earlier build's measurement; not re-run since).
  The unannotated run passes 256/256 and is what
  supplies the power activity.
- On a board, this port cannot be sampled at 50 MHz. It needs a register and a
  read-request/valid handshake, or a readout clock well below 30 MHz. That is
  wrapper work for the hardware phase, deliberately not done here.
- The clocked datapath is separate: it closes at 50 MHz with 4.42-5.52 ns of
  slack across the four variants.

## Board boundary (deliberately not crossed)

`report_drc` on the routed design returns 8 checks, 0 errors
(`doc/drc_routed.rpt`):

| Rule | Severity | What it means here |
|---|---|---|
| `NSTD-1` | Critical Warning | 79/79 ports have no IOSTANDARD |
| `UCIO-1` | Critical Warning | 79/79 ports have no pin LOC |
| `DPIP-1` x3, `DPOP-1`, `DPOP-2` | Warning | DSP48 pipelining suggestions |
| `ZPS7-1` | Warning | a Zynq design usually has a PS7 block; this one is PL-only |

Vivado states that the first two block bitstream generation, which is correct and
intentional: this repository is an implementation-and-power study, not a board
build. The hardware phase therefore starts with three concrete tasks, in order:
assign pins and I/O standards for the chosen board; register `rd_data` (see the
readout-port section) and give it a read handshake; wrap the engine in an
AXI-Lite or UART interface so it can be loaded and read from software.

## Variants

| Variant | Multiplier | Zeta ROM |
|---|---|---|
| V1 | DSP48 | BRAM |
| V2 | LUT | BRAM |
| V3 | DSP48 | LUT logic |
| V4 | LUT | LUT logic |

The `USE_DSP` knob covers the whole `fqmul` datapath; in V1/V3 synthesis also
absorbs the Barrett final subtract into a DSP48, so the DSP count is not the
number of multipliers.

`fqmul` is the same `a * b` in both variants. V2/V4 set `use_dsp = "no"`, so
Vivado infers a parallel LUT multiplier; it is not rewritten as a shift-add
chain. Only the Barrett reducer (`rtl/barrett.v`) uses shift-add, for its two
constant multiplies by `mu` and `q`.

## Verification

- `model/model.py`: plain `% 3329` golden model; 6/6 polynomial products
  match a schoolbook negacyclic oracle.
- `tb/tb_barrett.v`: exhaustive over all 2^24 = 16,777,216 24-bit inputs, a
  superset of the 3329^2 = 11,082,241 possible coefficient products.
- `tb/tb_fqmul.v`: both multiplier styles against `(a*b) % 3329`.
- `tb/tb_butterfly.v`: CT and GS corners, including `a+b > 4095`.
- `tb/tb_ntt_top.v`: full 256-point forward NTT and INTT round trip. The same
  testbench runs on the gate-level netlist and checks all 256 outputs through
  the readout port. Inputs are loaded through `wr_en` in behavioral mode and
  through the `RAM_INIT` preload in netlist mode.
- `tb/tb_ntt_all_vectors.v`: all six model vectors, forward NTT plus INTT
  round trip, loaded through `wr_en`.

## Reduction

`rtl/barrett.v` uses mu = floor(2^24 / 3329) = 5039:

```
q1 = p >> 10
q2 = q1 * mu          (mu = 2^12 + 2^10 - 2^6 - 2^4 - 1)
q3 = q2 >> 14
d  = p - q3 * 3329    (3329 = 2^11 + 2^10 + 2^8 + 1)
then one conditional subtraction
```

The coarser quotient estimate makes q3 conservative, so 0 <= d < 2q holds for
every 24-bit input; one conditional subtract is sufficient. Both constant
multiplies are shift-add trees; no divider and no `%` remain in the
synthesized RTL. The divider survives only in the testbench, as the golden
oracle.

## Spec deltas

`spec.pdf` in this directory is the assignment sheet this design was built
against. Four of its items are not implemented as written. They are listed here
once so they read as scope decisions rather than defects.

| Spec sheet | This design | Why |
|---|---|---|
| FSM: `LOAD`, 7 x `LAYER`, `BASEMUL`, `STORE`, `DONE` | `IDLE` -> 7 layers (+ drain) -> `SCALE` -> `DONE`; input arrives by `RAM_INIT` preload or the `wr_en` port | This is the NTT/INTT datapath engine, not the full ML-KEM multiplier. BASEMUL needs the 128 degree-1 polynomials the 7 layers produce plus the +/-zeta recombination; it belongs to the KeyGen/Encaps/Decaps layer listed as out of scope in the README. |
| UART output of the result | 32-bit `cycles` counter + `rd_addr`/`rd_data` readout | The readout port is the verification path: the same port is what the gate-level testbench checks and what a board wrapper would stream. Adding a UART core is wrapper work, not datapath work. |
| INTT final scale by `1441` | scale by `3303 = 128^-1 mod q` | `1441 = mont^2 * 128^-1` with `mont = 2^16 mod q` is the Montgomery-domain constant from the Kyber reference C. This datapath never enters the Montgomery domain: `model.py` is plain `% 3329`, so the 7 GS layers leave exactly a factor of `128^-1`. Both constants are correct in their own domain; `tb_ntt_top` proves `invntt(ntt(x)) == x` with `3303`. |
| `STORE` state | in-place RAM, no store pass | The transform is in-place, as the spec's own memory table asks; a separate copy-out pass would only add 256 cycles. |

Everything else in the sheet is implemented as specified: q = 3329, n = 256,
12-bit coefficients, incomplete 7-layer NTT, zeta[128] as bit-reversed powers of
17, CT/GS butterfly sharing one pipelined `fqmul`, shift-add Barrett, 50 MHz
constraint on xc7z020clg400-1, and the four V1..V4 knob combinations with
identical pins.
