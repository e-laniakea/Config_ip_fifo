# vivado -mode batch -source bench/vivado/check_cdc.tcl
set root [file normalize [file join [file dirname [info script]] ../..]]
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
    foreach {a b} [list $wc $rc $rc $wc] {
        set paths [get_timing_paths -from [get_clocks $a] -to [get_clocks $b] -max_paths [expr {$width + 10}]]
        if {[llength $paths] != $width} {error "expected $width constrained $a->$b paths"}
        foreach path $paths {
            if {[get_property REQUIREMENT $path] != 7.0} {error "unexpected Gray path requirement"}
        }
    }
    puts "PASS CDC $top depth=$depth bits=$width per direction"
    close_project
}