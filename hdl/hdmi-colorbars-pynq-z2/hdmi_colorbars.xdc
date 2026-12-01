# Pin assignments for the HDMI colour-bar test on a TUL PYNQ-Z2.
# Pins are from the PYNQ-Z2 board constraints (base.xdc), HDMI TX section.

# 125 MHz clock
set_property PACKAGE_PIN H16 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
# Tell the place-and-route tool this pin runs at 125 MHz (8 ns period). From
# that it works out the PLL's 25 and 125 MHz outputs and checks that every
# path between flip-flops is fast enough for them.
create_clock -period 8.000 [get_ports clk]

# HDMI OUT (the connector labelled "HDMI OUT" on the board).
# TMDS_33 is the HDMI/DVI electrical standard: a 3.3 V current-mode
# differential driver. Each _p/_n pair must be two pins of one differential
# pair on the chip, which these are.
set_property PACKAGE_PIN L16 [get_ports hdmi_out_clk_p]
set_property IOSTANDARD TMDS_33 [get_ports hdmi_out_clk_p]
set_property PACKAGE_PIN L17 [get_ports hdmi_out_clk_n]
set_property IOSTANDARD TMDS_33 [get_ports hdmi_out_clk_n]

set_property PACKAGE_PIN K17 [get_ports {hdmi_out_data_p[0]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_p[0]}]
set_property PACKAGE_PIN K18 [get_ports {hdmi_out_data_n[0]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_n[0]}]

set_property PACKAGE_PIN K19 [get_ports {hdmi_out_data_p[1]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_p[1]}]
set_property PACKAGE_PIN J19 [get_ports {hdmi_out_data_n[1]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_n[1]}]

set_property PACKAGE_PIN J18 [get_ports {hdmi_out_data_p[2]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_p[2]}]
set_property PACKAGE_PIN H18 [get_ports {hdmi_out_data_n[2]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_out_data_n[2]}]

# Hot plug detect: the monitor raises this when it is connected and on. It
# reaches the FPGA through a level shifter, and on some board revisions it
# may arrive inverted. We only show it on LD2; the design sends video either way.
set_property PACKAGE_PIN R19 [get_ports hdmi_out_hpd]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_out_hpd]

# Green LEDs LD0-LD3 (status, see hdmi_colorbars.v)
set_property PACKAGE_PIN R14 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]
set_property PACKAGE_PIN P14 [get_ports {led[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[1]}]
set_property PACKAGE_PIN N16 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[2]}]
set_property PACKAGE_PIN M14 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[3]}]
