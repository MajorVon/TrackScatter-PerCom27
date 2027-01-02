set script_dir [file dirname [file normalize [info script]]]
set root_dir [file normalize [file join $script_dir ..]]
set out_dir [file join $root_dir build n18_ila_32]
set bit_dir [file join $root_dir bitstreams]

file mkdir $out_dir
file mkdir $bit_dir
cd $out_dir

set ip_dir [file join $out_dir ip]
file mkdir $ip_dir
set ip_project_dir [file join $out_dir vio_ip_project]
create_project vio_ip_project $ip_project_dir -part xc7z010clg400-1 -force
create_ip -name vio -vendor xilinx.com -library ip -version 3.0 \
    -module_name vio_timing -dir $ip_dir
set_property -dict [list \
    CONFIG.C_NUM_PROBE_IN {0} \
    CONFIG.C_NUM_PROBE_OUT {2} \
    CONFIG.C_PROBE_OUT0_WIDTH {11} \
    CONFIG.C_PROBE_OUT0_INIT_VAL {000} \
    CONFIG.C_PROBE_OUT1_WIDTH {32} \
    CONFIG.C_PROBE_OUT1_INIT_VAL {00000000}] [get_ips vio_timing]
generate_target all [get_ips vio_timing]
close_project

set vio_dir [file join $ip_dir vio_timing]
read_verilog [file join $vio_dir synth vio_timing.v]
set saved_dir [pwd]
cd [file join $vio_dir hdl verilog]
foreach vio_source [glob -nocomplain *.v] { read_verilog $vio_source }
cd [file join $vio_dir hdl]
foreach vio_include [glob -nocomplain [file join $vio_dir hdl verilog *.vh]] {
    file copy -force $vio_include [file join $vio_dir hdl [file tail $vio_include]]
}
foreach vio_source [glob -nocomplain *.v] { read_verilog $vio_source }
cd $saved_dir

read_verilog [file join $root_dir src rf_shift_n18_ila_top_v3.v]
read_xdc [file join $root_dir constraints rf_shift_n18_ila.xdc]
synth_design -top rf_shift_n18_ila_top -part xc7z010clg400-1

create_debug_core u_ila_packet_long ila
set_property C_DATA_DEPTH 65536 [get_debug_cores u_ila_packet_long]
create_debug_port u_ila_packet_long probe
connect_debug_port u_ila_packet_long/clk [get_nets -of_objects [get_pins clk_6m25_buf_i/O]]
connect_debug_port u_ila_packet_long/probe0 [get_nets d19_sample]
connect_debug_port u_ila_packet_long/probe1 [get_nets shift_enable]

create_debug_core u_ila_rf_fast ila
set_property C_DATA_DEPTH 32768 [get_debug_cores u_ila_rf_fast]
for {set i 0} {$i < 10} {incr i} { create_debug_port u_ila_rf_fast probe }
foreach probe_index {0 1 2 4 5 6 7 8 10} {
    set_property port_width 1 [get_debug_ports "u_ila_rf_fast/probe$probe_index"]
}
connect_debug_port u_ila_rf_fast/clk [get_nets clk_50m_buf]
connect_debug_port u_ila_rf_fast/probe0 [get_nets d19_sample]
connect_debug_port u_ila_rf_fast/probe1 [get_nets shift_enable]
connect_debug_port u_ila_rf_fast/probe2 [get_nets e19_rf_switch]
set_property port_width 32 [get_debug_ports u_ila_rf_fast/probe3]
set width_nets [lsort -dictionary [get_nets d19_high_width[*]]]
connect_debug_port u_ila_rf_fast/probe3 $width_nets
connect_debug_port u_ila_rf_fast/probe4 [get_nets packet_done_pulse]
connect_debug_port u_ila_rf_fast/probe5 [get_nets tag_region_active]
connect_debug_port u_ila_rf_fast/probe6 [get_nets tag_bit]
connect_debug_port u_ila_rf_fast/probe7 [get_nets bpsk_phase]
connect_debug_port u_ila_rf_fast/probe8 [get_nets tag_symbol_boundary]
set_property port_width 5 [get_debug_ports u_ila_rf_fast/probe9]
connect_debug_port u_ila_rf_fast/probe9 [get_nets tag_symbol_index[*]]
connect_debug_port u_ila_rf_fast/probe10 [get_nets rf_carrier]

opt_design
place_design
route_design
write_bitstream -force [file join $bit_dir rf_shift_n18_ila_top_v3.bit]
write_debug_probes -force [file join $bit_dir rf_shift_n18_ila_top_v3.ltx]
puts "BUILD_TAG_V3_32BIT_OK BIT=[file join $bit_dir rf_shift_n18_ila_top_v3.bit] LTX=[file join $bit_dir rf_shift_n18_ila_top_v3.ltx]"
