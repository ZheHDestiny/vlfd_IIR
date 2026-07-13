
# FPGA Project — File Tree

Project root file/folder tree:

- display.v
- hp_filter2_with_accuracy.v
- top_gate.v
- driver/
  - CMakeLists.txt
  - fpga_audio_stream.cpp
  - fpga_filtered.wav
  - vlfd_ffi.h
  - driver_trace.csv
  - build/
  - build-mingw/
- iir_dc/
- name_display/
- name_display_rabbit/
- scripts/
  - design_highpass_fixedpoint.m
  - fft_analyze.m
  - synth_music.m
- sim/
  - open_vcd_all.bat
  - open_vcd.bat
  - run_sim.bat
  - tb_hp_filter.sv
  - tb_hp_filter_zeros.vcd
  - tb_hp_filter_sim.wdb
  - trace_zeros.csv
  - trace_impulse.csv
  - trace_step.csv
  - trace_constant.csv
- src/
  - hp_filter.v

Brief summary:
- `src/`: contains the main RTL sources. The filter implementation is in `src/hp_filter.v`.
- `sim/`: simulation testbench, generated waveforms, and CSV traces for verification and waveform inspection.
- `driver/`: host-side driver and example programs (C++ + CMake) for interacting with FPGA audio streams or offline playback.
- `iir_dc/`, `name_display/`, `name_display_rabbit/`: implementation outputs and project artifacts (bitstreams, XML reports, and other tool outputs) for different subprojects.
- `scripts/`: design and analysis scripts (MATLAB, etc.) used to generate fixed-point coefficients, perform frequency analysis, and synthesize test audio.

