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
    ROM["Zeta ROM<br/>128 x 12<br/>BRAM or distributed"]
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

## Datapath

- CT forward: `a' = a + b*z`, `b' = a - b*z` (mod q).
- GS inverse: `a' = a + b`, `b' = (b - a)*z` (mod q).
- `fqmul` is 2-stage: product register, then shift-add Barrett reduction.
- One butterfly is issued per cycle; the 2-stage latency is absorbed by the
  writeback pipeline. Forward NTT = 925 cycles.
- INTT runs the 7 GS layers, then a 256-cycle scale pass by `128^-1`.

## Memory

- Coefficient RAM: 256 x 12, in-place, 2 read + 2 write ports. On 7-series
  this maps to registers (Vivado Synth 8-4767); it is not a BRAM/LUTRAM.
- Zeta ROM: 128 x 12, single read port. The memory knob places it in BRAM
  (V1, V2) or distributed RAM (V3, V4).

## Variants

| Variant | Multiplier | Zeta ROM |
|---|---|---|
| V1 | DSP48 | BRAM |
| V2 | LUT shift-add | BRAM |
| V3 | DSP48 | distributed |
| V4 | LUT shift-add | distributed |

The `USE_DSP` knob covers the whole `fqmul` datapath; in V1/V3 synthesis also
absorbs the Barrett final subtract into a DSP48, so the DSP count is not the
number of multipliers.

## Verification

- `model/model.py`: plain `% 3329` golden model; 6/6 polynomial products
  match a schoolbook negacyclic oracle.
- `tb/tb_barrett.v`: exhaustive over all 2^24 = 16,777,216 24-bit inputs, a
  superset of the 11,075,585 possible coefficient products.
- `tb/tb_fqmul.v`: both multiplier styles against `(a*b) % 3329`.
- `tb/tb_butterfly.v`: CT and GS corners, including `a+b > 4095`.
- `tb/tb_ntt_top.v`: full 256-point forward NTT and INTT round trip. The same
  testbench runs on the gate-level netlist and checks all 256 outputs through
  the readout port.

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
