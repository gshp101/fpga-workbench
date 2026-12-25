# Pin assignments for the HDMI pass-through on a TUL PYNQ-Z2.
# Pins are from the PYNQ-Z2 board constraints (base.xdc), HDMI RX and TX sections.

# 125 MHz clock
set_property PACKAGE_PIN H16 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 8.000 [get_ports clk]

# HDMI IN (the connector labelled "HDMI IN" on the board).
# The termination resistors TMDS needs are on the board, not in the chip.
set_property PACKAGE_PIN N18 [get_ports hdmi_in_clk_p]
set_property IOSTANDARD TMDS_33 [get_ports hdmi_in_clk_p]
set_property PACKAGE_PIN P19 [get_ports hdmi_in_clk_n]
set_property IOSTANDARD TMDS_33 [get_ports hdmi_in_clk_n]
# The Pi's pixel clock: 25.175 MHz is 39.7 ns.
create_clock -period 39.700 [get_ports hdmi_in_clk_p]

set_property PACKAGE_PIN V20 [get_ports {hdmi_in_data_p[0]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_p[0]}]
set_property PACKAGE_PIN W20 [get_ports {hdmi_in_data_n[0]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_n[0]}]

set_property PACKAGE_PIN T20 [get_ports {hdmi_in_data_p[1]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_p[1]}]
set_property PACKAGE_PIN U20 [get_ports {hdmi_in_data_n[1]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_n[1]}]

set_property PACKAGE_PIN N20 [get_ports {hdmi_in_data_p[2]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_p[2]}]
set_property PACKAGE_PIN P20 [get_ports {hdmi_in_data_n[2]}]
set_property IOSTANDARD TMDS_33 [get_ports {hdmi_in_data_n[2]}]

# Hot plug (we drive it: 1 = "a monitor is connected") and DDC, the I2C bus
# the Pi reads our EDID on. Level shifters on the board convert to 5 V.
set_property PACKAGE_PIN T19 [get_ports hdmi_in_hpd]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_in_hpd]
set_property PACKAGE_PIN U14 [get_ports hdmi_in_scl]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_in_scl]
set_property PACKAGE_PIN U15 [get_ports hdmi_in_sda]
set_property IOSTANDARD LVCMOS33 [get_ports hdmi_in_sda]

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

# Button BTN0
set_property PACKAGE_PIN D19 [get_ports btn0]
set_property IOSTANDARD LVCMOS33 [get_ports btn0]

# Green LEDs LD0-LD3 (status, see hdmi_passthrough.v)
set_property PACKAGE_PIN R14 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]
set_property PACKAGE_PIN P14 [get_ports {led[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[1]}]
set_property PACKAGE_PIN N16 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[2]}]
set_property PACKAGE_PIN M14 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[3]}]
