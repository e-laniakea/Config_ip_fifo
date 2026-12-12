# =============================================================================
# Vivado 2022.2 Batch Script: Artix-7 (xc7a35tcpg236-1) OOC Synthesis Benchmark
# Compares Config_ip_fifo vs Xilinx fifo_generator v13.2 across 5 matched configs:
#   1. async_bram_std_32x512          (Async 32->32, D=512,  Standard, BRAM)
#   2. async_bram_fwft_32x512         (Async 32->32, D=512,  FWFT,     BRAM)
#   3. async_lutram_fwft_32x64        (Async 32->32, D=64,   FWFT,     LUTRAM)
#   4. async_asym_32to256_bram_fwft   (Async 32->256,D=2048, FWFT,     BRAM)
#   5. sync_bram_fwft_32x512          (Sync  32->32, D=512,  FWFT,     BRAM)
# All clocks constrained to 100 MHz (10.0 ns) for exact Fmax comparison.
# =============================================================================
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir ".." ".."]]
set rtl_dir    [file join $repo_root "rtl"]
set cdc_tcl    [file join $repo_root "constraints" "config_fifo_cdc.tcl"]
set rpt_dir    [file join $repo_root "build" "synth_reports"]
set xproj_dir  [file join $repo_root "build" "vivado_synth"]

file mkdir $rpt_dir
set group [expr {$argc ? [lindex $argv 0] : "all"}]
if {$group ni {ours vendor hp all}} {error "Use ours, vendor, hp or all"}

set part "xc7a35tcpg236-1"
set rtl_files [list \
    [file join $rtl_dir "fifo_cdc_sync.v"] \
    [file join $rtl_dir "fifo_rst_sync.v"] \
    [file join $rtl_dir "fifo_mem.v"] \
    [file join $rtl_dir "fifo_wptr_ctrl.v"] \
    [file join $rtl_dir "fifo_rptr_ctrl.v"] \
    [file join $rtl_dir "fifo_fwft_adapter.v"] \
    [file join $rtl_dir "config_fifo.v"] \
]

# -----------------------------------------------------------------------------
# Part 1: Synthesize Config_ip_fifo (5 OOC configurations)
# -----------------------------------------------------------------------------
# Format: {cfg_name async ww rw wd fwft mem pf pe}
set our_configs [list \
    [list async_bram_std_32x512        1 32  32  512 0 BRAM   384 128] \
    [list async_bram_fwft_32x512       1 32  32  512 1 BRAM   384 128] \
    [list async_lutram_fwft_32x64      1 32  32   64 1 LUTRAM  48  16] \
    [list async_asym_32to256_bram_fwft 1 32 256 2048 1 BRAM  1536  64] \
    [list sync_bram_fwft_32x512        0 32  32  512 1 BRAM   384 128] \
]

foreach hp {0 1} {
if {$group eq "vendor" || ($group eq "hp" && !$hp) || ($group eq "ours" && $hp)} {continue}
foreach cfg $our_configs {
    lassign $cfg name is_async ww rw wd fwft mem pf pe
    if {$hp} {set name "hp_$name"}
    puts "=================================================================="
    puts "SYNTH OURS: $name (async=$is_async W=${ww}->${rw} D=$wd fwft=$fwft mem=$mem)"
    puts "=================================================================="

    create_project -in_memory -part $part
    read_verilog $rtl_files

    synth_design -top config_fifo -part $part -mode out_of_context \
        -generic FIFO_ASYNC=$is_async \
        -generic WRITE_WIDTH=$ww \
        -generic READ_WIDTH=$rw \
        -generic WRITE_DEPTH=$wd \
        -generic FWFT_MODE=$fwft \
        -generic SYNC_STAGES=2 \
        -generic PROG_FULL_THRESH=$pf \
        -generic PROG_EMPTY_THRESH=$pe \
        -generic MEM_TYPE=\"$mem\" \
        -generic FIRST_WORD_MSB=1 \
        -generic RESET_SYNC_EN=1 \
        -generic HIGH_PERFORMANCE=$hp

    create_clock -name wclk -period 10.000 [get_ports wclk]
    if {$is_async != 0} {
        create_clock -name rclk -period 10.000 [get_ports rclk]
        source $cdc_tcl
    }

    report_utilization -file [file join $rpt_dir "ours_${name}_util.rpt"]
    report_timing_summary -delay_type min_max -max_paths 5 -file [file join $rpt_dir "ours_${name}_timing.rpt"]
    close_project
}
}

# -----------------------------------------------------------------------------
# Part 2: Synthesize Xilinx fifo_generator v13.2 (5 matched OOC configurations)
# -----------------------------------------------------------------------------
if {$group in {ours hp}} {puts "CUSTOM_FIFO_OOC_DONE"; return}
create_project -force xfifo_synth $xproj_dir -part $part

# Format: {cfg_name impl perf ww rw wd rd pf pe is_async use_safety}
set xil_configs [list \
    [list async_bram_std_32x512        Independent_Clocks_Block_RAM       Standard_FIFO           32  32  512 512  384 128 1 1] \
    [list async_bram_fwft_32x512       Independent_Clocks_Block_RAM       First_Word_Fall_Through 32  32  512 512  384 128 1 1] \
    [list async_lutram_fwft_32x64      Independent_Clocks_Distributed_RAM First_Word_Fall_Through 32  32   64  64   48  16 1 0] \
    [list async_asym_32to256_bram_fwft Independent_Clocks_Block_RAM       First_Word_Fall_Through 32 256 2048 256 1536  64 1 1] \
    [list sync_bram_fwft_32x512        Common_Clock_Block_RAM             First_Word_Fall_Through 32  32  512 512  384 128 0 0] \
]

set ip_runs {}
foreach cfg $xil_configs {
    lassign $cfg name impl perf ww rw wd rd pf pe is_async use_safety
    set ip_name "x_${name}"
    create_ip -name fifo_generator -vendor xilinx.com -library ip -version 13.2 -module_name $ip_name

    set props [list \
        CONFIG.Fifo_Implementation $impl \
        CONFIG.Performance_Options $perf \
        CONFIG.Input_Data_Width $ww \
        CONFIG.Input_Depth $wd \
        CONFIG.Output_Data_Width $rw \
        CONFIG.Output_Depth $rd \
        CONFIG.Almost_Full_Flag {true} \
        CONFIG.Almost_Empty_Flag {true} \
        CONFIG.Programmable_Full_Type {Single_Programmable_Full_Threshold_Constant} \
        CONFIG.Full_Threshold_Assert_Value $pf \
        CONFIG.Programmable_Empty_Type {Single_Programmable_Empty_Threshold_Constant} \
        CONFIG.Empty_Threshold_Assert_Value $pe \
        CONFIG.Valid_Flag {true} \
        CONFIG.Write_Acknowledge_Flag {true} \
        CONFIG.Overflow_Flag {true} \
        CONFIG.Underflow_Flag {true} \
    ]
    if {$is_async != 0} {
        lappend props CONFIG.Write_Data_Count {true} CONFIG.Read_Data_Count {true}
    } else {
        lappend props CONFIG.Data_Count {true}
    }
    if {$use_safety != 0} {
        lappend props CONFIG.Enable_Safety_Circuit {true}
    }

    set_property -dict $props [get_ips $ip_name]
    generate_target all [get_ips $ip_name]
    create_ip_run [get_ips $ip_name]
    lappend ip_runs "${ip_name}_synth_1"
}

puts "Launching 5 Xilinx FIFO Generator OOC synthesis runs..."
launch_runs $ip_runs -jobs 4
foreach r $ip_runs {
    wait_on_run $r
    set st [get_property STATUS [get_runs $r]]
    puts "Run $r status: $st"
    if {[string first "Complete" $st] < 0} {
        error "Xilinx IP synth run $r failed: $st"
    }
}
close_project

# Open each Xilinx IP synthesized DCP and report utilization + 100 MHz timing
foreach cfg $xil_configs {
    lassign $cfg name impl perf ww rw wd rd pf pe is_async use_safety
    set ip_name "x_${name}"
    set dcp [file join $xproj_dir "xfifo_synth.gen" "sources_1" "ip" $ip_name "${ip_name}.dcp"]
    if {![file exists $dcp]} {
        set dcp [file join $xproj_dir "xfifo_synth.runs" "${ip_name}_synth_1" "${ip_name}.dcp"]
    }
    puts "Reporting Xilinx DCP: $dcp"
    open_checkpoint $dcp

    # Ensure exact 100 MHz (10.0 ns) clock constraints on all clock ports
    if {$is_async != 0} {
        create_clock -name wr_clk -period 10.000 [get_ports wr_clk]
        create_clock -name rd_clk -period 10.000 [get_ports rd_clk]
    } else {
        create_clock -name clk -period 10.000 [get_ports clk]
    }

    report_utilization -file [file join $rpt_dir "xilinx_${name}_util.rpt"]
    report_timing_summary -delay_type min_max -max_paths 5 -file [file join $rpt_dir "xilinx_${name}_timing.rpt"]
    close_design
}

puts "FIFO_OOC_DONE $group $rpt_dir"
