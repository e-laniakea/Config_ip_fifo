# vivado -mode batch -source bench/vivado/check_cdc.tcl
set root [file normalize [file join [file dirname [info script]] ../..]]
set reports [file join $root build cdc_reports]
file mkdir $reports
set observations [list "Vivado OOC. 10 ns write clock, 7 ns read clock. Check physical skew again after routing."]
foreach {top wc rc depth width} {config_fifo wclk rclk 64 7 config_fifo_axis s_axis_aclk m_axis_aclk 64 7 config_fifo_axis s_axis_aclk m_axis_aclk 512 10} {
    create_project -in_memory -part xc7a35tcpg236-1
    read_verilog [glob [file join $root rtl *.v]]
    set generic [expr {$top eq "config_fifo" ? "WRITE_DEPTH=$depth" : "DEPTH=$depth"}]
    synth_design -top $top -mode out_of_context -generic $generic
    create_clock -period 10 [get_ports $wc]
    create_clock -period 7 [get_ports $rc]
    if {$top eq "config_fifo_axis"} {current_instance u_fifo}
    source [file join $root constraints config_fifo_cdc.tcl]
    if {[llength $stage0] != $width} {error "unexpected Gray width"}
    if {$depth == 64 && ![llength $lutram_mem]} {error "missing LUTRAM leaf cells"}
    current_instance
    if {$top eq "config_fifo_axis"} {
        set m_clr [get_pins -quiet -hier -filter {NAME =~ "*u_mrst_sync/rst_pipe_reg*/CLR"}]
        if {[llength $m_clr] != 2} {error "Missing M-domain reset bridge"}
        set_false_path -from [get_ports m_axis_aresetn] -to $m_clr
    }
    set stem [file join $reports "${top}_$depth"]
    report_cdc -details -file $stem.cdc.rpt
    report_exceptions -file $stem.exceptions.rpt
    report_utilization -file $stem.util.rpt
    report_timing_summary -delay_type min_max -max_paths 3 -file $stem.timing.rpt
    check_timing -file $stem.check.rpt
    if {"route" in $argv} {
        # OOC implementation exercise only. A board project supplies real
        # clock source locations and timing constraints for external ports.
        set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports $wc]
        set_property HD.CLK_SRC BUFGCTRL_X0Y1 [get_ports $rc]
        opt_design
        place_design
        route_design
        report_route_status -file $stem.route.rpt
        report_bus_skew -file $stem.skew.rpt
        report_timing_summary -delay_type min_max -max_paths 3 -file $stem.routed.rpt
    }
    foreach {a b} [list $wc $rc $rc $wc] {
        set paths [get_timing_paths -from [get_clocks $a] -to [get_clocks $b] -max_paths [expr {$width + 10}]]
        if {[llength $paths] != $width} {error "expected $width constrained $a->$b paths"}
        foreach path $paths {
            if {[get_property REQUIREMENT $path] != 7.0} {error "unexpected Gray path requirement"}
            if {[get_property SLACK $path] < 0.0} {error "Gray max-delay failed"}
        }
    }
    puts "PASS CDC $top depth=$depth bits=$width per direction"
    lappend observations "PASS $top depth=$depth bits=$width per direction, max delay 7 ns, bus skew constraint 7 ns"
    close_project
}
set fd [open [file join $root results cdc_summary.txt] w]
puts $fd [join $observations "\n"]
close $fd
