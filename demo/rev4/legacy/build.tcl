if {[version -short] ne "2022.2"} {error "Vivado 2022.2 required"}
set here [file normalize [file dirname [info script]]]
set demo [file dirname [file dirname $here]]
set ip [file dirname $demo]
set key [lindex $argv 0]
if {![regexp {^(fx[12]|ft[0-3]|fs[0-2])$} $key]} {error "unsupported image"}
set_param general.maxThreads 1
set files [concat [glob $ip/rtl/*.v] [list $demo/common/demo_bridge.v]]
set bank [string index $key 2]
set options {}
switch [string range $key 0 1] {
    fx {
        set top fifo_$key
        lappend files $here/fifo_fx.v $demo/campaign_extra/fx_banks.v
    }
    ft {
        set top async_strict
        lappend files $here/async_strict.v
        set options [list -generic "BANK=$bank"]
    }
    fs {
        set top sync_batch
        lappend files $here/sync_batch.v $here/matrix_core.v
        set options [list -generic "BANK=$bank"]
    }
}
foreach f $files {read_verilog $f}
read_xdc $demo/common/board.xdc
synth_design -part xc7a35tfgg484-2 -top $top -flatten_hierarchy rebuilt {*}$options
set_param general.maxThreads 2
report_utilization -file synth.rpt
# Retain related-clock setup and hold analysis. The two BUFGCE trees can
# have unequal insertion delays. Add hold margin only on direct Gray nets.
if {![string match fs* $key]} {
    set first [get_cells -hier -quiet -regexp {.*u_sync_(w2r|r2w)/sync_pipe_reg\[0\]\[[0-9]+\]$}]
    if {![llength $first]} {error "No Gray synchronizer endpoints"}
    set_min_delay 0.16 -to [get_pins -of_objects $first -filter {REF_PIN_NAME==D}]
}
opt_design
place_design
if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]<0.6} {phys_opt_design}
if {![string match fs* $key]} {phys_opt_design -aggressive_hold_fix}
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
puts "RUN_TIMING $key WNS=$wns WHS=$whs"
if {$wns eq "" || $whs eq "" || $wns<0 || $whs<0} {error "Timing failure for $key"}
set bad [get_drc_violations -quiet -filter {NAME =~ REQP-1839* || NAME =~ REQP-1840*}]
if {[llength $bad]} {error "BRAM async control violation $bad"}
write_bitstream -force $key.bit
puts "RUN_OK $key"
exit 0
