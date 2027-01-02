set script_dir [file dirname [file normalize [info script]]]
set root_dir [file normalize [file join $script_dir ..]]
set bit_file [file join $root_dir bitstreams rf_shift_n18_ila_top_v3.bit]
set probes_file [file join $root_dir bitstreams rf_shift_n18_ila_top_v3.ltx]

catch {open_hw}
catch {connect_hw_server -url TCP:127.0.0.1:3121}

set target [lindex [get_hw_targets */xilinx_tcf/Digilent/*] 0]
if {$target eq ""} {
    error "No Digilent JTAG target found"
}
current_hw_target $target
catch {close_hw_target}
set_property PARAM.FREQUENCY 3000000 $target
open_hw_target

set dev [lindex [get_hw_devices xc7z010*] 0]
if {$dev eq ""} {
    error "No xc7z010 device found"
}

current_hw_device $dev
set_property PROGRAM.FILE $bit_file $dev
if {[file exists $probes_file]} {
    set_property PROBES.FILE $probes_file $dev
}
program_hw_devices $dev
refresh_hw_device $dev
puts "PROGRAM_TAG_V3_OK DEVICE=$dev JTAG_HZ=[get_property PARAM.FREQUENCY $target]"
puts "PROGRAM_ILAS=[get_hw_ilas]"
