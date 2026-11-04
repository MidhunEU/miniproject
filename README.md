# NTT mini-project - plain-language map

Title: An Area and Energy-Efficient, Pipelined NTT Accelerator for PQC on FPGA.
Board: Zynq-7000 (xc7z020clg400-1). Tool: Vivado 2026.1.
Question: is the smallest/fastest NTT also the lowest-energy one?

## Where things stand (against the 9 steps)

| Step | State | Evidence |
|---|---|---|
| 1 SPEC | done | `doc/spec.pdf` + block/flow diagrams in `doc/` |
| 2 MODEL | done | `model/model.py` + `model/vectors/` (26 hex, 6 cases, 6/6 vs schoolbook) |
| 3 RTL | done, with simplifications (below) | `rtl/` 4 files, `tb/` 3 files |
| 4 SIM | done | `TB_* PASS` in Vivado GUI + `REPRODUCE.txt` |
| 5 SYNTH | done V1..V4 | `synth/results/V*/util.rpt,timing.rpt` + `results.csv` |
| 6 POWER-A | done | `P_vec_W`, `E_A_uJ` columns in `results.csv` |
| 7 POWER-B | done in batch; GUI rerun optional | `P_saif_W`/`E_saif_uJ` in `results.csv`, `synth/saif_power.sh`, `results/V*/V*.saif.gz` |
| 8 BOARD | blocked | institutional permission (no board access) |
| 9 REPORT | pending | one table + two bar charts |

Honest simplifications vs the original step list:
- 4 RTL files (addmod/submod logic inlined in `butterfly.v` for clarity).
- No UART, no LOAD/STORE states: testbench pokes `dut.ram[]` directly;
  board readout goes through the `rd_addr/rd_data` port instead.
- No separate BASEMUL state in `ntt_top`: top does NTT/INTT layers (+ scale
  pass for INTT). Full poly-mul via NTT is proven in `model.py`, not in RTL.
- MEM knob = zeta ROM placement, not coeff RAM. Reason: the 2-read-2-write
  coeff RAM fits nowhere but registers on 7-series (Vivado Synth 8-4767,
  visible in every run's vivado.log). This is disclosed, not hidden; it becomes
  a report observation (it is WHY published designs use fancier memory schemes).
- 26 vector files, not 20 (6 cases x NTT/INTT in+out + fixed poly + ROM).

## Folders

- `model/` - the answer key. `model.py` is plain `% 3329` Python, no Montgomery
  tricks. `gen_vectors.py` makes the hex files the testbenches read.
- `rtl/` - the design. Start at `ntt_top.v` (FSM), then `butterfly.v`, `fqmul.v`.
- `tb/` - the checkers. Each prints PASS/FAIL with counts, never just waves.
- `synth/` - one flow: `synth_one.tcl` + `ntt.xdc`, run `./run_all.sh`,
  read `results/results.csv`. Old flow archived under `synth/archive/`.
  Order for a fresh clone: `./run_all.sh` (builds routed.dcp), then
  `./saif_power.sh` (Level-B SAIF power).
- `doc/` - `spec.pdf`, `ntt_block_diagram.png`, `ntt_flowchart.png`, and
  `gui_steps.txt` (Vivado demo/viva cheat-sheet).
- `REPRODUCE.txt` - every command ever run, with expected outputs. If this file
  and the folders survive, the project is reproducible. Nothing else matters.

## Key numbers (Level A vectorless + Level B SAIF)

Timing: V1 DSP+BRAMrom is fastest (925 cyc @73.5MHz = 12.58us, E_A 2.82uJ).
Level-A vectorless power is nearly flat (0.222-0.224W) because the tool guesses
toggles. Level-B SAIF (activity from a gate-level sim that passes 256/256):
V1 0.184W/2.32uJ, V2 0.185W/2.37uJ, V3 0.191W/2.56uJ, V4 0.184W/2.34uJ -
all four within ~4% of each other at this activity level; DSP saves area/FFs
(11875 LUT/3416 FF for V1 vs 12257/3526 for V4) but not power, and zeta ROM
placement (BRAM vs distributed) does not move power meaningfully.
Note: XSim SDF-annotated timing sims show deterministic 9-67/256 capture artifacts
(static timing closes, +5.5..+6.4ns slack); activity is taken from the passing
functional gate-level run - see REPRODUCE.txt and `synth/saif_power.sh`.

## If something breaks

- xsim "Failed to link": relaunch Vivado from a terminal after
  `export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu` (already in `~/.bashrc`).
- `$readmemh` file-not-found in GUI sim: copy the needed `.hex` files into
  `<project>.sim/sim_1/behav/xsim/`.
- `collect.py` exits: a knob broke (DSP/BRAM counts wrong) - read its message,
  do not hand-edit the CSV.
- `clockInfo.txt`, `.Xil/`, `vivado*.jou/log` reappear after every Vivado run:
  delete them, they are gitignored.
