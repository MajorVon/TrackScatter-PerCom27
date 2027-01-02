# Tag_v3 physical constraints. Runtime tag VIO is internal and adds no package pin.
# The verified EBAZ4205 wiring remains: N18 clock, D19 comparator, E19 RF switch,
# and R18/P20/V20 debug outputs.
set_property PACKAGE_PIN N18 [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -name clk_50m -period 20.000 [get_ports clk_50m]
create_generated_clock -name clk_6m25 -source [get_pins clk_buf_i/O] -divide_by 8 [get_pins clk_6m25_buf_i/O]

set_property PACKAGE_PIN D19 [get_ports comparator_in]
set_property IOSTANDARD LVCMOS33 [get_ports comparator_in]
set_property PULLDOWN true [get_ports comparator_in]

set_property PACKAGE_PIN E19 [get_ports rf_sw_out]
set_property IOSTANDARD LVCMOS33 [get_ports rf_sw_out]
set_property DRIVE 8 [get_ports rf_sw_out]
set_property SLEW FAST [get_ports rf_sw_out]

set_property PACKAGE_PIN R18 [get_ports debug_d19_out]
set_property IOSTANDARD LVCMOS33 [get_ports debug_d19_out]
set_property DRIVE 8 [get_ports debug_d19_out]
set_property SLEW FAST [get_ports debug_d19_out]

set_property PACKAGE_PIN P20 [get_ports debug_e19_out]
set_property IOSTANDARD LVCMOS33 [get_ports debug_e19_out]
set_property DRIVE 8 [get_ports debug_e19_out]
set_property SLEW FAST [get_ports debug_e19_out]

set_property PACKAGE_PIN V20 [get_ports debug_bpsk_out]
set_property IOSTANDARD LVCMOS33 [get_ports debug_bpsk_out]
set_property DRIVE 8 [get_ports debug_bpsk_out]
set_property SLEW FAST [get_ports debug_bpsk_out]

set_false_path -from [get_ports comparator_in]
