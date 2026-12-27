set rtl_files {
    hardware/rtl/accumulator_buffer.v
    hardware/rtl/systolic_pe.v
    hardware/rtl/systolic_array_accum.v
    hardware/rtl/k_tile_accumulator_controller.v
    hardware/rtl/simd_postprocess.v
    hardware/rtl/accelerator_streaming_simd_top.v
    hardware/rtl/accelerator_axi_lite_ctrl.v
    hardware/rtl/accelerator_axis_stream_bridge.v
    hardware/rtl/accelerator_axi_top.v
}

set output_dir "build/synthesis/axi"
file mkdir $output_dir

puts "=========================================="
puts "FULL AXI ACCELERATOR SYNTHESIS (OOC)"
puts "Target: Nexys A7-100T"
puts "Part: xc7a100tcsg324-1"
puts "=========================================="

read_verilog -sv $rtl_files

synth_design \
    -top accelerator_axi_top \
    -part xc7a100tcsg324-1 \
    -mode out_of_context \
    -flatten_hierarchy rebuilt

# Configuration bank voltage properties for Nexys A7-100T (3.3V Bank 0)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

# Primary 100 MHz clock constraint
create_clock -name clk -period 10.000 [get_ports clk]

# Virtual I/O timing constraints for standalone OOC IP timing verification
set non_clk_inputs [remove_from_collection [all_inputs] [get_ports clk]]
set_input_delay  -clock clk -max 2.000 $non_clk_inputs
set_input_delay  -clock clk -min 0.500 $non_clk_inputs
set_output_delay -clock clk -max 2.000 [all_outputs]
set_output_delay -clock clk -min 0.500 [all_outputs]

report_utilization \
    -file "$output_dir/axi_utilization.rpt"

report_timing_summary \
    -file "$output_dir/axi_timing.rpt"

report_clock_utilization \
    -file "$output_dir/axi_clocks.rpt"

check_timing -verbose \
    -file "$output_dir/axi_timing_checks.rpt"

write_checkpoint -force "$output_dir/axi_synth.dcp"

write_verilog -force "$output_dir/axi_synth.v"

puts "=========================================="
puts "AXI SYNTHESIS COMPLETED"
puts "=========================================="

exit
