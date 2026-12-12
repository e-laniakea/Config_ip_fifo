# Invoke with Vivado 2022.2 in batch mode. There is no JTAG or programming step.
if {[version -short] ne "2022.2"} {error "Vivado 2022.2 required"}
set_param general.maxThreads 1
set here [file normalize [file dirname [info script]]]
set ip [file dirname [file dirname $here]]
set out $ip/results/rev4/ooc
file mkdir $out
create_project -in_memory -part xc7a35tfgg484-2
read_verilog [glob $ip/rtl/*.v]
read_verilog $here/ooc.v
synth_design -mode out_of_context -top fifo_rev4_ooc -flatten_hierarchy rebuilt
set_param general.maxThreads 2
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
create_clock -period 10 -name wc [get_ports wclk]
create_clock -period 8 -name rc [get_ports rclk]
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports wclk]
set_property HD.CLK_SRC BUFGCTRL_X0Y1 [get_ports rclk]
foreach {clock outputs} {
    wc {full[*] wr_ack[*]}
    rc {empty[*] valid[*] wide[*] narrow[*]}
} {
    set_output_delay -clock $clock -max 1.0 [get_ports $outputs]
    set_output_delay -clock $clock -min -0.1 [get_ports $outputs]
}
foreach dut {packer unpacker} {
    current_instance $dut
    source $ip/constraints/config_fifo_cdc.tcl
    if {[llength $stage0]!=11} {error "wrong Gray bus width in $dut"}
    current_instance
}
opt_design
place_design
route_design
report_drc -file $out/drc.rpt
report_bus_skew -file $out/skew.rpt
report_cdc -details -file $out/cdc.rpt
report_utilization -file $out/utilization.rpt
report_route_status -file $out/routing.rpt
report_timing_summary -delay_type min_max -file $out/timing.rpt
set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set ram36 [llength [get_cells -hier -filter {REF_NAME =~ RAMB36*}]]
set bad [get_drc_violations -quiet -filter {NAME =~ REQP-1839* || NAME =~ REQP-1840*}]
if {$setup<0 || $hold<0 || $ram36<4 || [llength $bad]} {error "OOC timing or BRAM checks failed: $setup $hold $ram36 $bad"}
foreach {from to} {wc rc rc wc} {
    set paths [get_timing_paths -from [get_clocks $from] -to [get_clocks $to] -max_paths 32]
    if {[llength $paths]!=22} {error "missing CDC paths $from to $to, got [llength $paths]"}
    foreach p $paths {
        if {[get_property REQUIREMENT $p]!=8.0 || [get_property SLACK $p]<0} {error "Gray timing failed"}
    }
}
set fp [open $out/summary.txt w]
puts $fp "PASS OOC pack 32 to 64 FWFT HP1, unpack 64 to 32 Standard HP0, write 100 MHz, read 125 MHz"
puts $fp "RAMB36=$ram36 WNS=$setup WHS=$hold. Four 11-bit Gray buses, 8 ns path bound."
close $fp
puts "OOC_PASS $ram36 $setup $hold"
exit 0
