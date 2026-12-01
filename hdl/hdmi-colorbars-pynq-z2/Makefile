# Shared build rules are in ../openXC7.mk; the chip database is generated
# into ../chipdb/ on the first build.
#
#   make           -> hdmi_colorbars.bit   (Verilog -> yosys -> nextpnr-xilinx -> fasm2frames -> xc7frames2bit)
#   make program   -> loads it with openFPGALoader (the IDE's Program button
#                     uses jtagprog/program.py instead)
FAMILY  = zynq7
PART    = xc7z020clg400-1
BOARD   = pynq_z1
PROJECT = hdmi_colorbars
CHIPDB ?= ../chipdb

# The top module is in hdmi_colorbars.v; these files hold the other modules.
ADDITIONAL_SOURCES = hdmi_clocks.v video_timing.v tmds_encoder.v tmds_serializer.v

include ../openXC7.mk

# --- Apple Silicon workaround -------------------------------------------
# fpga-as (the new one-step FASM -> bitstream assembler) is packaged for
# Linux only, so on macOS we use the older two-step prjxray tools, which
# openXC7 says produce the same frames:
#   fasm2frames:   FASM (which config bits are set) -> list of config frames
#   xc7frames2bit: frames -> .bit file with the header/commands the FPGA expects
# This later recipe replaces openXC7.mk's fpga-as one (make warns
# "overriding recipe"; that's expected).
${PROJECT}.frames: ${PROJECT}.fasm
	fasm2frames --part ${PART} --db-root ${PRJXRAY_DB_DIR}/${FAMILY} $< > $@

${PROJECT}.bit: ${PROJECT}.frames
	xc7frames2bit --part_file ${PRJXRAY_DB_DIR}/${FAMILY}/${PART}/part.yaml --part_name ${PART} --frm_file $< --output_file $@
