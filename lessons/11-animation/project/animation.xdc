# Pin assignments for this lesson on the TUL PYNQ-Z2.
# Each line ties one port of the top module to one pin of the chip.
# (The simulator reads this file too, to know what is wired to what.)

# 125 MHz clock
set_property PACKAGE_PIN H16 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 8.000 [get_ports clk]

# Push buttons BTN0-BTN3 (1 = pressed)
set_property PACKAGE_PIN D19 [get_ports {btn[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {btn[0]}]
set_property PACKAGE_PIN D20 [get_ports {btn[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {btn[1]}]
set_property PACKAGE_PIN L20 [get_ports {btn[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {btn[2]}]
set_property PACKAGE_PIN L19 [get_ports {btn[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {btn[3]}]

# Slide switches SW0-SW1 (1 = on)
set_property PACKAGE_PIN M20 [get_ports {sw[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {sw[0]}]
set_property PACKAGE_PIN M19 [get_ports {sw[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {sw[1]}]

# Green LEDs LD0-LD3
set_property PACKAGE_PIN R14 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]
set_property PACKAGE_PIN P14 [get_ports {led[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[1]}]
set_property PACKAGE_PIN N16 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[2]}]
set_property PACKAGE_PIN M14 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[3]}]

# HDMI OUT. TMDS_33 is the HDMI/DVI electrical standard; each _p/_n pair is
# one differential pair on the chip.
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
