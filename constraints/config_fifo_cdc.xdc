# =============================================================================
# Scoped Vivado XDC Timing Constraints for config_fifo (FIFO_ASYNC = 1)
# Attach with: read_xdc -ref config_fifo constraints/config_fifo_cdc.xdc
#
# Bounding Gray-coded CDC pointer paths with set_max_delay -datapath_only
# (rather than a blanket set_false_path) guarantees inter-bit skew stays
# strictly below one source clock period so at most 1 Gray bit transitions
# per destination clock sampling window (per Cummings CDC guidelines).
# =============================================================================
set wclk_obj [get_clocks -quiet -of_objects [get_ports wclk]]
set rclk_obj [get_clocks -quiet -of_objects [get_ports rclk]]

if {[llength $wclk_obj] > 0 && [llength $rclk_obj] > 0} {
    set wclk_period [get_property -min PERIOD $wclk_obj]
    set rclk_period [get_property -min PERIOD $rclk_obj]
    set min_period  [expr {$wclk_period < $rclk_period ? $wclk_period : $rclk_period}]

    # Write Gray pointer -> Read synchronizer stage 0
    set wptr_regs [get_cells -quiet -hier -filter {NAME =~ "*u_wptr_ctrl/wptr_reg*"}]
    set w2r_regs  [get_cells -quiet -hier -filter {NAME =~ "*u_sync_w2r/sync_pipe_reg[0]*"}]
    if {[llength $wptr_regs] > 0 && [llength $w2r_regs] > 0} {
        set_max_delay -datapath_only -from $wptr_regs -to $w2r_regs $min_period
    }

    # Read Gray pointer -> Write synchronizer stage 0
    set rptr_regs [get_cells -quiet -hier -filter {NAME =~ "*u_rptr_ctrl/rptr_reg*"}]
    set r2w_regs  [get_cells -quiet -hier -filter {NAME =~ "*u_sync_r2w/sync_pipe_reg[0]*"}]
    if {[llength $rptr_regs] > 0 && [llength $r2w_regs] > 0} {
        set_max_delay -datapath_only -from $rptr_regs -to $r2w_regs $min_period
    }

    # Distributed LUT-RAM async write->read array crossing (protected by Gray-pointer protocol)
    set lutram_mem   [get_cells -quiet -hier -filter {NAME =~ "*u_mem/*G_LUTRAM.mem_reg*"}]
    set lutram_rdata [get_cells -quiet -hier -filter {NAME =~ "*u_mem/*G_LUTRAM.rdata_q_reg*"}]
    if {[llength $lutram_mem] > 0 && [llength $lutram_rdata] > 0} {
        set_false_path -from $lutram_mem -to $lutram_rdata
    }

    # Asynchronous reset pins into reset synchronizer
    set rst_pins [get_pins -quiet -hier -filter {NAME =~ "*u_*rst_sync/rst_pipe_reg*/CLR"}]
    if {[llength $rst_pins] > 0} {
        set_false_path -to $rst_pins
    }
}
