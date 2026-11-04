# ntt.xdc — estimates only (no board pins yet; board TBD).
# 50 MHz target; Fmax derived from WNS. Unconstrained I/O warnings expected.
create_clock -period 20.000 -name clk [get_ports clk]
