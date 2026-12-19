# Separate fitted pin report. Do not replace the project's normal SDC analysis.
project_open pistorm
create_timing_netlist -model slow
create_clock -period [lindex $quartus(args) 0] -waveform [list 0 [lindex $quartus(args) 1]] [get_ports PI_CLK]
update_timing_netlist
report_datasheet -file fitted-io.txt
delete_timing_netlist
project_close
