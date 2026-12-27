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
puts "FULL AXI ACCELERATOR SYNTHESIS"
puts "Target: Nexys A7-100T"
puts "Part: xc7a100tcsg324-1"
puts "=========================================="

read_verilog -sv $rtl_files

synth_design \
    -top accelerator_axi_top \
    -part xc7a100tcsg324-1 \
    -flatten_hierarchy full

create_clock -name clk -period 10.000 [get_ports clk]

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