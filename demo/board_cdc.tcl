# Apply the original IP constraints only to the asynchronous DUT.
set fifo_dir [file normalize [file join [file dirname [info script]] ..]]
current_instance backend/u_fifo
source $fifo_dir/constraints/config_fifo_cdc.tcl
current_instance
