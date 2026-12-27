set_param general.maxThreads 8

set out_dir "build/implementation/axi"
file mkdir $out_dir

puts "\n=========================================="
puts "AXI ACCELERATOR PHYSICAL IMPLEMENTATION"
puts "=========================================="

open_checkpoint "build/synthesis/axi/axi_synth.dcp"

puts "\n===== DESIGN AND CONSTRAINT CHECK ====="
puts "Design: [current_design]"
report_clocks -file "$out_dir/clocks.rpt"
report_io -file "$out_dir/io.rpt"

puts "\n===== OPTIMIZATION ====="
opt_design

puts "\n===== PLACEMENT ====="
place_design

puts "\n===== PHYSICAL OPTIMIZATION ====="
phys_opt_design

puts "\n===== ROUTING ====="
route_design

puts "\n===== POST-ROUTE TIMING ====="
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file "$out_dir/timing_summary.rpt"

puts "\n===== POST-ROUTE UTILIZATION ====="
report_utilization -file "$out_dir/utilization.rpt"

puts "\n===== ROUTING STATUS ====="
report_route_status -file "$out_dir/route_status.rpt"

puts "\n===== DESIGN RULE CHECK ====="
report_drc -file "$out_dir/drc.rpt"

puts "\n===== SAVE IMPLEMENTED CHECKPOINT ====="
write_checkpoint -force "$out_dir/axi_routed.dcp"

puts "\n=========================================="
puts "PHYSICAL IMPLEMENTATION COMPLETED"
puts "=========================================="

exit
