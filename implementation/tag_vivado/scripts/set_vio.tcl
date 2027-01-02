if {$argc < 1} {
    error "Usage: vivado -mode batch -source set_vio.tcl -tclargs <signed_offset_cycles> <tag_hex>"
}

if {$argc == 1} {
    set offset 0
    set tag_hex [lindex $argv 0]
} else {
    set offset [lindex $argv 0]
    set tag_hex [lindex $argv 1]
}
if {![string is integer -strict $offset] || $offset < -1024 || $offset > 1023} {
    error "signed_offset_cycles must be an integer in the range -1024..1023"
}
if {![regexp {^[0-9a-fA-F]{1,8}$} $tag_hex]} {
    error "tag_hex must contain 1..8 hexadecimal digits for tag_bits_vio (32-bit)"
}
set tag_value [string toupper $tag_hex]
set tag_value [string repeat 0 [expr {8 - [string length $tag_value]}]]$tag_value

set script_dir [file dirname [file normalize [info script]]]
set root_dir [file normalize [file join $script_dir ..]]
set probes_file [file join $root_dir bitstreams rf_shift_n18_ila_top_v3.ltx]
if {![file exists $probes_file]} {
    error "Probes file not found: $probes_file"
}

proc find_vio_probe {vio probe_name} {
    foreach candidate [get_hw_probes -of_objects $vio] {
        if {[get_property NAME $candidate] eq $probe_name} {
            return $candidate
        }
    }
    return ""
}

catch {open_hw}
catch {connect_hw_server -url TCP:127.0.0.1:3121}
set target [lindex [get_hw_targets */xilinx_tcf/Digilent/*] 0]
if {$target eq ""} { error "No Digilent JTAG target found" }
current_hw_target $target
catch {close_hw_target}
set_property PARAM.FREQUENCY 3000000 $target
open_hw_target

set dev [lindex [get_hw_devices xc7z010*] 0]
if {$dev eq ""} { error "No xc7z010 device found" }
current_hw_device $dev
set_property PROBES.FILE $probes_file $dev
refresh_hw_device $dev

set vio [lindex [get_hw_vios] 0]
if {$vio eq ""} { error "No VIO core found in the programmed Tag_v3 design" }
set timing_probe [find_vio_probe $vio timing_offset_cycles_vio]
set tag_probe [find_vio_probe $vio tag_bits_vio]
if {$timing_probe eq ""} { error "VIO probe timing_offset_cycles_vio not found" }
if {$tag_probe eq ""} { error "VIO probe tag_bits_vio not found" }

set raw_offset [expr {$offset & 0x7FF}]
set offset_value [format "%03X" $raw_offset]
set_property OUTPUT_VALUE $offset_value $timing_probe
set_property OUTPUT_VALUE $tag_value $tag_probe
commit_hw_vio $vio
refresh_hw_device $dev

set timing_readback [get_property OUTPUT_VALUE $timing_probe]
set tag_readback [get_property OUTPUT_VALUE $tag_probe]
puts "TAG_V3_VIO_SET_OK OFFSET=$offset OFFSET_HEX=$offset_value TAG_HEX=0x$tag_value"
puts "TAG_V3_VIO_READBACK OFFSET_HEX=$timing_readback TAG_HEX=$tag_readback"
close_hw_target
