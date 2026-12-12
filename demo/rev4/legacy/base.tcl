if {[version -short] ne "2022.2"} {error "Vivado 2022.2 required"}
set here [file normalize [file dirname [info script]]]
set demo [file dirname [file dirname $here]]
set ip [file dirname $demo]
if {[lindex $argv 0] ne "fs3"} {error "expected fs3"}
set_param general.maxThreads 1
foreach f [concat [glob $ip/rtl/*.v] [list $demo/common/demo_bridge.v $here/matrix_core.v $here/sync_base.v]] {
    read_verilog $f
}
read_xdc $demo/common/board.xdc
synth_design -part xc7a35tfgg484-2 -top sync_base -flatten_hierarchy rebuilt
set_param general.maxThreads 2
report_utilization -file synth.rpt
opt_design
place_design
if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]<0.6} {phys_opt_design}
route_design
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
if {$wns<0 || $whs<0} {
    phys_opt_design -directive AggressiveExplore
    set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
    set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
}
report_timing_summary -report_unconstrained -file timing.rpt
report_utilization -file utilization.rpt
report_drc -file drc.rpt
report_cdc -file cdc.rpt
report_route_status -file routing.rpt
puts "RUN_TIMING fs3 WNS=$wns WHS=$whs"
if {$wns eq "" || $whs eq "" || $wns<0 || $whs<0} {error "Timing failure for fs3"}
set bad [get_drc_violations -quiet -filter {NAME =~ REQP-1839* || NAME =~ REQP-1840*}]
if {[llength $bad]} {error "BRAM async control violation $bad"}
write_bitstream -force fs3.bit
puts "RUN_OK fs3"
exit 0
