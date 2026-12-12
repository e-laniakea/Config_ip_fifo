# One Vivado 2022.2 process. Both BUFGCEs share a 50 MHz source.
if {[version -short] ne "2022.2"} {error "Vivado 2022.2 required"}
set_param general.maxThreads 2
set here [file normalize [file dirname [info script]]]
set demo [file dirname $here]
set ip [file dirname $demo]
foreach src [concat [glob $ip/rtl/*.v] [list $demo/common/demo_bridge.v $here/pair.v $here/fifo_rev4.v]] {
    read_verilog $src
}
read_xdc $demo/common/board.xdc
synth_design -top fifo_rev4 -part xc7a35tfgg484-2 -flatten_hierarchy none
report_utilization -file synth.rpt
# Common-clock hardware replay: keep full setup and hold checks between
# both clock trees. Add vector-wide skew checks for each Gray crossing.
set buses 0
foreach dir {w2r r2w} {
    set allpins [get_cells -hier -regexp [format {.*u_sync_%s/sync_pipe_reg\[0\]\[[0-9]+\]$} $dir]]
    set groups [dict create]
    foreach p $allpins {
        set parent [get_property PARENT $p]
        dict lappend groups $parent $p
    }
    dict for {name cells} $groups {
        if {[llength $cells] != 3} {error "unexpected CDC width $name"}
        set srcs {}
        foreach c $cells {
            set d [get_pins -of_objects $c -filter {REF_PIN_NAME==D}]
            set src [all_fanin -flat -startpoints_only -only_cells -to $d]
            if {[llength $src]!=1 || ![get_property IS_SEQUENTIAL $src]} {error "invalid source for $d"}
            lappend srcs [lindex $src 0]
        }
        if {[llength [lsort -unique $srcs]]!=3} {error "aliased source bus $name"}
        set_bus_skew -from $srcs -to $cells 20.0
        # The independent BUFGCE trees have unequal insertion delays. Give
        # the hold optimizer explicit margin on the short register crossings.
        set_min_delay 0.160 -from $srcs -to $cells
        incr buses
    }
}
if {$buses!=16} {error "expected 16 Gray buses, saw $buses"}
opt_design
place_design
phys_opt_design -aggressive_hold_fix
route_design -directive Explore
if {[get_property SLACK [get_timing_paths -delay_type min -max_paths 1]] < 0} {
    phys_opt_design -directive AggressiveExplore
}
write_checkpoint -force routed.dcp
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
report_utilization -file utilization.rpt
report_timing_summary -delay_type min_max -report_unconstrained -file timing.rpt
report_bus_skew -file skew.rpt
report_cdc -details -file cdc.rpt
report_route_status -file routing.rpt
report_drc -file drc.rpt
set brams [llength [get_cells -hier -filter {REF_NAME =~ RAMB*}]]
set bad [get_drc_violations -quiet -filter {NAME =~ REQP-1839* || NAME =~ REQP-1840*}]
puts "FIFO_TIMING WNS=$wns WHS=$whs BRAM=$brams BUSES=$buses"
if {$wns eq "" || $whs eq "" || $wns<0 || $whs<0} {error "timing did not close"}
if {$brams<8 || [llength $bad]} {error "BRAM missing or async control DRC: $bad"}
write_bitstream -force fifo_rev4.bit
puts "FIFO_BUILT 46494638"
exit 0
