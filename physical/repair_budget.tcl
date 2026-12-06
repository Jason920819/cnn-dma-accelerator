# The wide product pipeline needs more short-path buffers after CTS.
# Keep the same slack targets and repair budget for every compute width.
if {![llength [info commands repair_with_flow_defaults]]} {
    rename repair_timing_helper repair_with_flow_defaults
    proc repair_timing_helper {args} {
        repair_with_flow_defaults -max_buffer_percent 80 {*}$args
    }
}
