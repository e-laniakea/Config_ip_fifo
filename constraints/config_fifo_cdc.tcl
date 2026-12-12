# =============================================================================
# Vivado Tcl timing constraints for one synthesized async config_fifo.
# Run after create_clock: source this file at the OOC root, or current_instance
# into the FIFO before sourcing. Do not use read_xdc (restricted Tcl parser).
#
# Bounding Gray-coded CDC pointer paths with set_max_delay -datapath_only
# (rather than a blanket set_false_path) bounds physical delays relative to
# the faster clock. A slow receiver may legitimately skip Gray pointer values.
# =============================================================================
set wclk_obj [get_clocks -quiet -of_objects [get_pins -hier -filter {NAME =~ "*u_wptr_ctrl/wbin_reg*/C"}]]
set rclk_obj [get_clocks -quiet -of_objects [get_pins -hier -filter {NAME =~ "*u_rptr_ctrl/rbin_reg*/C"}]]

if {[llength $wclk_obj] != 1 || [llength $rclk_obj] != 1} {
    error "config_fifo CDC: expected one clock on each async FIFO port; load after clocks, for async instances only"
} else {
    set wclk_period [get_property PERIOD $wclk_obj]
    set rclk_period [get_property PERIOD $rclk_obj]
    set min_period  [expr {$wclk_period < $rclk_period ? $wclk_period : $rclk_period}]

    foreach dir {w2r r2w} {
        set stage0 [get_cells -quiet -hier -regexp [format {.*u_sync_%s/sync_pipe_reg\[0\]\[[0-9]+\]$} $dir]]
        set stage1 [get_cells -quiet -hier -regexp [format {.*u_sync_%s/sync_pipe_reg\[1\]\[[0-9]+\]$} $dir]]
        if {![llength $stage0] || [llength $stage0] != [llength $stage1]} {
            error "config_fifo CDC $dir: missing or incomplete synchronizer endpoints"
        }
        set src_bus {}
        foreach dst $stage0 {
            set dpin [get_pins -of_objects $dst -filter {REF_PIN_NAME == D}]
            set src [all_fanin -flat -startpoints_only -only_cells -to $dpin]
            if {[llength $src] != 1 || ![get_property IS_SEQUENTIAL $src]} {
                error "config_fifo CDC $dir: expected one registered source for $dst"
            }
            set_max_delay -datapath_only -from $src -to $dst $min_period
            lappend src_bus [lindex $src 0]
        }
        if {[llength [lsort -unique $src_bus]] != [llength $stage0]} {
            error "config_fifo CDC $dir has duplicated pointer sources"
        }
        # Apply one vector-wide skew constraint. A separate per-bit skew
        # constraint would never compare the arrival times of adjacent bits.
        set_bus_skew -from $src_bus -to $stage0 $min_period
        puts "GRAY_BUS_SKEW $dir [llength $src_bus] bits $min_period ns"
        puts "config_fifo CDC $dir: constrained [llength $stage0] registered bit paths, limit $min_period ns"
    }

    # Distributed LUT-RAM async write->read array crossing (protected by Gray-pointer protocol)
    set lutram_mem   [get_cells -quiet -hier -filter {NAME =~ "*u_mem/*G_LUTRAM.mem_reg*" && IS_PRIMITIVE && PRIMITIVE_LEVEL != MACRO}]
    set lutram_rdata [get_cells -quiet -hier -filter {NAME =~ "*u_mem/*G_LUTRAM.rdata_q_reg*"}]
    if {[llength $lutram_mem] > 0 && [llength $lutram_rdata] > 0} {
        set_false_path -from $lutram_mem -to $lutram_rdata
        puts "config_fifo CDC LUTRAM: [llength $lutram_mem] leaf cells to [llength $lutram_rdata] read registers"
    } elseif {[llength $lutram_mem] || [llength $lutram_rdata]} {
        error "config_fifo CDC LUTRAM: incomplete match ([llength $lutram_mem] memory, [llength $lutram_rdata] read registers)"
    }

    # Asynchronous reset pins into reset synchronizer
    set rst_pins [get_pins -quiet -hier -filter {NAME =~ "*u_*rst_sync/rst_pipe_reg*/CLR"}]
    if {[llength $rst_pins] > 0} {
        set_false_path -to $rst_pins
    }
}
