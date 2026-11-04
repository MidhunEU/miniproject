ARCHIVE - Oct-13 flow (superseded, do not use for tables)
=========================================================
run_one.tcl + constraints.xdc: older flow using `-generic MEM_STYLE=...`.
NOTE: run_one.tcl is not runnable against the current tree - it reads the
removed rtl/addmod.v and rtl/submod.v and the retired MEM_STYLE parameter.
Its V1/V2 .txt results (Oct 13, same RTL generation as now except the
MEM_STYLE-param vs ROM_BRAM-ifdef change) were valid then:
  V1 DSP+BRAM: 11876 LUT / 2 DSP / 0.226W-class
  V2 LUT+BRAM: 12161 LUT / 0 DSP / 0.222W-class
Kept for provenance only. Flow of record is now ../synth_one.tcl + ../ntt.xdc
with results in ../results/V{1..4}/. Never mix archive numbers with V-results.
