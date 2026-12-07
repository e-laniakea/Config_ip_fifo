# =============================================================================
# Vivado 2022.2 Batch Script: Xilinx FIFO Generator v13.2 Behavioral Benchmark
# Generates 4 Independent-Clocks Block-RAM FWFT FIFOs (depths 16/32/64/128)
# and simulates all 8 fifodepthcalculationmadeeasy2.pdf workloads in XSim.
# =============================================================================
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir ".." ".."]]
set sim_proj   [file join $repo_root "build" "vivado_sim"]
set csv_out    [file join $repo_root "build" "xfifo_depth_metrics.csv"]

file delete -force $sim_proj
create_project -force xfifo_sim $sim_proj -part xc7a35tcpg236-1

foreach d {16 32 64 128} {
    set mod "xfifo_d${d}"
    create_ip -name fifo_generator -vendor xilinx.com -library ip -version 13.2 -module_name $mod
    set_property -dict [list \
        CONFIG.Fifo_Implementation {Independent_Clocks_Block_RAM} \
        CONFIG.Performance_Options {First_Word_Fall_Through} \
        CONFIG.Input_Data_Width {32} \
        CONFIG.Input_Depth $d \
        CONFIG.Output_Data_Width {32} \
        CONFIG.Output_Depth $d \
        CONFIG.Write_Data_Count {true} \
        CONFIG.Read_Data_Count {true} \
        CONFIG.Valid_Flag {true} \
        CONFIG.Overflow_Flag {true} \
        CONFIG.Underflow_Flag {true} \
        CONFIG.Enable_Safety_Circuit {true} \
    ] [get_ips $mod]
    generate_target simulation [get_ips $mod]
}

add_files -fileset sim_1 [file join $script_dir "xfifo_tb.sv"]
set_property top xfifo_tb [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
set_property -name {xsim.simulate.xsim.more_options} -value "-testplusarg METRICS_FILE=$csv_out" -objects [get_filesets sim_1]

launch_simulation
close_sim -force
close_project
puts "XFIFO_SIM_DONE: $csv_out"
