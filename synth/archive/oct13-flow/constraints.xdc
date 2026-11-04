# constraints.xdc — 50 MHz board-agnostic clock (PL fabric timing only).
# Board pin mapping comes later when the exact Zynq-7000 board model is known.
create_clock -period 20.000 -name clk -waveform {0.000 10.000} [get_ports clk]
set_input_delay 2.0 -clock clk [all_inputs]
set_output_delay 2.0 -clock clk [all_outputs]
