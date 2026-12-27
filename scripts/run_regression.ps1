<#
.SYNOPSIS
    Runs the RTL regression suite (Core, AXI4, and UART Host testbenches) using Icarus Verilog.
.EXAMPLE
    . "C:\oss-cad-suite\oss-cad-suite\environment.ps1"
    powershell -ExecutionPolicy Bypass -File scripts\run_regression.ps1
#>

$ErrorActionPreference = "Stop"

$buildDir = "build\regression"
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

$coreRtl = @(
    "hardware/rtl/accumulator_buffer.v",
    "hardware/rtl/systolic_pe.v",
    "hardware/rtl/systolic_array_accum.v",
    "hardware/rtl/k_tile_accumulator_controller.v",
    "hardware/rtl/simd_postprocess.v",
    "hardware/rtl/accelerator_streaming_simd_top.v"
)

$axiRtl = $coreRtl + @(
    "hardware/rtl/accelerator_axi_lite_ctrl.v",
    "hardware/rtl/accelerator_axis_stream_bridge.v",
    "hardware/rtl/accelerator_axi_top.v"
)

$uartHostRtl = $axiRtl + @(
    "hardware/rtl/uart_rx.v",
    "hardware/rtl/uart_packet_rx.v",
    "hardware/rtl/uart_packet_dispatcher.v",
    "hardware/rtl/uart_axi_lite_master.v",
    "hardware/rtl/uart_axi_stream_master.v",
    "hardware/rtl/uart_accelerator_host.v"
)

$tests = @(
    @{ Name = "mac_pe";                   Files = @("hardware/rtl/mac_pe.v", "hardware/tb/mac_pe_tb.v") },
    @{ Name = "systolic_pe";              Files = @("hardware/rtl/systolic_pe.v", "hardware/tb/systolic_pe_tb.v") },
    @{ Name = "systolic_array";           Files = @("hardware/rtl/systolic_pe.v", "hardware/rtl/systolic_array.v", "hardware/tb/systolic_array_tb.v") },
    @{ Name = "activation_buffer";        Files = @("hardware/rtl/activation_buffer.v", "hardware/tb/activation_buffer_tb.v") },
    @{ Name = "weight_buffer";            Files = @("hardware/rtl/weight_buffer.v", "hardware/tb/weight_buffer_tb.v") },
    @{ Name = "accumulator_buffer";       Files = @("hardware/rtl/accumulator_buffer.v", "hardware/tb/accumulator_buffer_tb.v") },
    @{ Name = "simd_postprocess_pipe";    Files = @("hardware/rtl/simd_postprocess.v", "hardware/tb/simd_postprocess_pipeline_tb.v") },
    @{ Name = "streaming_simd_top";       Files = $coreRtl + @("hardware/tb/accelerator_streaming_simd_tb.v") },
    @{ Name = "axi_lite_ctrl";            Files = @("hardware/rtl/accelerator_axi_lite_ctrl.v", "hardware/tb/accelerator_axi_lite_ctrl_tb.v") },
    @{ Name = "axis_stream_bridge";       Files = @("hardware/rtl/accelerator_axis_stream_bridge.v", "hardware/tb/accelerator_axis_stream_bridge_tb.v") },
    @{ Name = "axis_error";               Files = @("hardware/rtl/accelerator_axis_stream_bridge.v", "hardware/tb/accelerator_axis_error_tb.v") },
    @{ Name = "axi_system";               Files = $axiRtl + @("hardware/tb/accelerator_axi_system_tb.v") },
    @{ Name = "uart_loopback";            Files = @("hardware/rtl/uart_rx.v", "hardware/rtl/uart_tx.v", "hardware/tb/uart_loopback_tb.v") },
    @{ Name = "uart_packet_rx";           Files = @("hardware/rtl/uart_packet_rx.v", "hardware/tb/uart_packet_rx_tb.v") },
    @{ Name = "uart_packet_dispatcher";   Files = @("hardware/rtl/uart_packet_dispatcher.v", "hardware/tb/uart_packet_dispatcher_tb.v") },
    @{ Name = "uart_axi_lite_master";     Files = @("hardware/rtl/uart_axi_lite_master.v", "hardware/rtl/accelerator_axi_lite_ctrl.v", "hardware/tb/uart_axi_lite_master_tb.v") },
    @{ Name = "uart_axi_stream_master";   Files = @("hardware/rtl/uart_axi_stream_master.v", "hardware/tb/uart_axi_stream_master_tb.v") },
    @{ Name = "uart_accelerator_host";    Files = $uartHostRtl + @("hardware/tb/uart_accelerator_host_tb.v") }
)

$passed = 0
$failed = 0

Write-Host "=========================================="
Write-Host "HYBRID AI ACCELERATOR RTL REGRESSION SUITE"
Write-Host "=========================================="

foreach ($t in $tests) {
    $outVvp = Join-Path $buildDir "$($t.Name).vvp"
    & iverilog -g2012 -o $outVvp $t.Files
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[FAIL - COMPILE] $($t.Name)" -ForegroundColor Red
        $failed++
        continue
    }

    $output = & vvp $outVvp 2>&1
    $hasFail = ($output | Where-Object { ($_ -cmatch "FAIL:|FAILED|FATAL:") -and ($_ -notmatch "FAILED:\s*0\b") }).Count -gt 0
    if ($LASTEXITCODE -ne 0 -or $hasFail) {
        Write-Host "[FAIL - SIM]     $($t.Name)" -ForegroundColor Red
        ($output | Select-Object -Last 5) | ForEach-Object { Write-Host "                 $_" -ForegroundColor DarkYellow }
        $failed++
    } else {
        Write-Host "[PASS]           $($t.Name)" -ForegroundColor Green
        $passed++
    }
}

Write-Host "------------------------------------------"
Write-Host "Summary: $passed passed, $failed failed (Total: $($tests.Count))"

if ($failed -gt 0) {
    exit 1
}
