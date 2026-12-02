# Lesson project: `make` builds overlay.bit for the board.
# The build rules are shared with the projects in hdl/ (../../hdl/openXC7.mk),
# and so is the chip database (../../hdl/chipdb).
FAMILY  = zynq7
PART    = xc7z020clg400-1
BOARD   = pynq_z1
PROJECT = overlay
CHIPDB ?= ../../hdl/chipdb

ADDITIONAL_SOURCES = sprite.v bouncer.v video_timing.v hdmi_clocks.v tmds_encoder.v tmds_serializer.v hdmi_out.v

include ../../hdl/openXC7.mk

# Apple Silicon: build the bitstream with the two-step prjxray tools (see
# hdl/blinky-pynq-z2/Makefile for why).
${PROJECT}.frames: ${PROJECT}.fasm
	fasm2frames --part ${PART} --db-root ${PRJXRAY_DB_DIR}/${FAMILY} $< > $@

${PROJECT}.bit: ${PROJECT}.frames
	xc7frames2bit --part_file ${PRJXRAY_DB_DIR}/${FAMILY}/${PART}/part.yaml --part_name ${PART} --frm_file $< --output_file $@
