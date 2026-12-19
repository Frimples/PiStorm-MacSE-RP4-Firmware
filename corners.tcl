# Re-analyse the same fitted logic for both asymmetries of a divide-by-five clock.
project_open pistorm
foreach corner {slow fast} {
    foreach duty {40 50 60} {
        create_timing_netlist -model $corner
        read_sdc duty$duty.sdc
        update_timing_netlist
        foreach test {setup hold} {
            set paths [get_timing_paths -$test -npaths 1 -from_clock [get_clocks PI_CLK] -to_clock [get_clocks PI_CLK]]
            if {[get_collection_size $paths] == 0} {error "No PI_CLK paths"}
            foreach_in_collection p $paths {
                set slack [get_path_info $p -slack]
                puts "CHECK $corner $duty $test $slack"
                if {$slack <= 0.0} {error "Timing failed"}
            }
        }
        delete_timing_netlist
    }
}
project_close
