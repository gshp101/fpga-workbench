# Shared build rules are in ../openXC7.mk; the chip database is generated
# into ../chipdb/ on the first build.
#
#   make           -> hdmi_passthrough.bit
#   make program   -> loads it with openFPGALoader (the IDE's Program button
#                     uses jtagprog/program.py instead)
#   make sim       -> runs the simulation test (needs Verilator, see README.md)
FAMILY  = zynq7
PART    = xc7z020clg400-1
BOARD   = pynq_z1
PROJECT = hdmi_passthrough
CHIPDB ?= ../chipdb

# The top module is in hdmi_passthrough.v; these files hold the other modules.
# The last two are the colour bars' output path, used as they are.
ADDITIONAL_SOURCES = input_clocks.v tmds_receiver.v tmds_decoder.v channel_align.v edid_rom.v ../hdmi-colorbars-pynq-z2/tmds_encoder.v ../hdmi-colorbars-pynq-z2/tmds_serializer.v

include ../openXC7.mk

# --- Apple Silicon workaround -------------------------------------------
# fpga-as is packaged for Linux only, so use the older two-step prjxray tools
# (explained in ../hdmi-colorbars-pynq-z2/Makefile). make warns "overriding
# recipe"; that's expected.
${PROJECT}.frames: ${PROJECT}.fasm
	fasm2frames --part ${PART} --db-root ${PRJXRAY_DB_DIR}/${FAMILY} $< > $@

${PROJECT}.bit: ${PROJECT}.frames
	xc7frames2bit --part_file ${PRJXRAY_DB_DIR}/${FAMILY}/${PART}/part.yaml --part_name ${PART} --frm_file $< --output_file $@

.PHONY: sim
sim:
	mkdir -p sim_build
	verilator --binary --timing -j 0 -O3 -Wno-fatal -Wno-WIDTH -Wno-PINMISSING -Wno-MULTIDRIVEN -Wno-ZERODLY --sched-zero-delay --timescale 1ns/1ps \
	    --top-module tb -Mdir sim_build/tb sim/tb_passthrough.sv ../hdmi-colorbars-pynq-z2/video_timing.v ${TOP_VERILOG} ${ADDITIONAL_SOURCES} ../../boardsim/models/xilinx_cells.v
	sim_build/tb/Vtb
