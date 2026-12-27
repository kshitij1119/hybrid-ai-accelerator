# Verification Results

## 1. Verification Summary

Verification covers four progressive levels:
1. **Software Golden Reference:** Bit-exact INT8 fixed-point Python model validated against FP32 PyTorch baseline on MNIST.
2. **Block-Level & End-to-End MNIST RTL Simulation:** Unit testbenches across all compute/memory modules plus an automated 100-image end-to-end MNIST RTL validation suite.
3. **AXI4 & UART Host Subsystem RTL Simulation:** Dedicated protocol, error-handling, and full-system testbenches for AXI4-Lite, AXI4-Stream, and the UART-to-AXI host bridge.
4. **FPGA Synthesis & Post-Route Verification:** Vivado 2026.1 synthesis, placement, routing, and static timing analysis on `xc7a100tcsg324-1` at 100 MHz.

---

## 2. End-to-End MNIST RTL Validation (100-Image Subset)

Executed via `scripts/run_mnist_validation.ps1` driving `hardware/tb/mnist_end_to_end_tb.v`:

| Metric | Result |
|---|---:|
| Software FP32 reference accuracy (MNIST test set) | 97.40% |
| Software INT8 bit-exact reference accuracy (MNIST test set) | 97.37% |
| RTL end-to-end images attempted | 100 |
| **RTL end-to-end images verified bit-exactly** | **100** |
| Failed images | 0 |
| Script / runtime errors | 0 |

### What Each Image Test Checks
1. Exports image-specific quantized inputs, Layer 1 weights/biases, and expected reference vectors.
2. Simulates Layer 1 (`784 → 64`) K-tile execution through the RTL accelerator.
3. Verifies Layer 1 post-processed hidden activations bit-for-bit against the Python reference.
4. Feeds verified hidden activations into Layer 2 (`64 → 10`) RTL execution.
5. Verifies Layer 2 accumulator outputs, post-processed logits, and predicted class against the reference.

> **Important Distinction:** `100 / 100` is the bit-exact RTL verification pass rate on the selected 100-image subset. It confirms hardware-to-software equivalence, not 100% MNIST classification accuracy.

---

## 3. RTL Testbench Coverage Matrix

| Subsystem | Testbenches (`hardware/tb/`) | Verified Behaviors |
|---|---|---|
| **Arithmetic & Systolic Array** | `mac_pe_tb.v`, `systolic_pe_tb.v`, `systolic_array_tb.v`, `systolic_array_accum_tb.v`, `systolic_array_boundary_tb.v`, `systolic_array_timing_tb.v`, `systolic_array_stress_tb.v` | Signed INT8×INT8→INT32 MAC, shadow/active weight swap, boundary conditions, timing alignment, 128-transaction stress |
| **Buffers & Controllers** | `activation_buffer_tb.v`, `activation_buffer_controller_tb.v`, `weight_buffer_tb.v`, `weight_buffer_controller_tb.v`, `accumulator_buffer_tb.v`, `accumulator_buffer_controller_tb.v` | Dual-bank read/write isolation, bank swap handshakes, address sequencing |
| **K-Tile & SIMD Pipeline** | `k_tile_accumulator_controller_tb.v`, `simd_postprocess_tb.v`, `simd_postprocess_pipeline_tb.v`, `simd_postprocess_mnist_tb.v`, `simd_accumulator_integration_tb.v`, `accelerator_top_tb.v`, `accelerator_k_tile_top_tb.v`, `accelerator_k_tile_simd_top_tb.v`, `accelerator_k_tile_full_system_tb.v`, `accelerator_k_tile_python_reference_tb.v`, `accelerator_streaming_simd_tb.v` | Multi-tile accumulation, zero-seed vs. accumulate-seed, pipelined bias/requant/round/ReLU, back-to-back streaming jobs |
| **MNIST Layer & End-to-End** | `mnist_first_layer_tb.v`, `mnist_first_layer_requant_tb.v`, `mnist_second_layer_tb.v`, `mnist_end_to_end_tb.v` | Layer 1, Layer 1 requant, Layer 2, and full 2-layer end-to-end MNIST inference |
| **AXI4-Lite & AXI4-Stream** | `accelerator_axi_lite_ctrl_tb.v`, `accelerator_axis_stream_bridge_tb.v`, `accelerator_axis_error_tb.v`, `accelerator_axi_system_tb.v` | Register read/write, byte strobes, `SLVERR` on invalid/RO writes, 5-word tile framing, `TLAST` error detection, backpressure, full AXI system run |
| **UART-to-AXI Host Bridge** | `uart_loopback_tb.v`, `uart_packet_rx_tb.v`, `uart_packet_dispatcher_tb.v`, `uart_axi_lite_master_tb.v`, `uart_axi_stream_master_tb.v`, `uart_accelerator_host_tb.v` | Serial RX/TX framing, `0xA5` sync & XOR checksum, command dispatch (`0x01`/`0x02`/`0x10`), unsupported command flagging, full UART-to-AXI host integration |

---

## 4. FPGA Implementation Verification (Vivado 2026.1)

- **Design:** `accelerator_axi_top` on `xc7a100tcsg324-1` @ 100 MHz
- **Post-Route Timing:** WNS = `+0.647 ns`, TNS = `0.000 ns`, WHS = `+0.026 ns`, THS = `0.000 ns` (`0` failing endpoints across `8,483` endpoints)
- **Routing:** `8,591 / 8,591` routable nets routed, `0` routing errors
- **Utilization:** `5,341` LUTs (`8.42%`), `3,564` FFs (`2.81%`, `0` latches), `16` DSP48E1 (`6.67%`), `0` BRAM

See [fpga_implementation.md](fpga_implementation.md) for complete reports.

---

## 5. Reproduction Commands

From the repository root in Windows PowerShell with OSS CAD Suite installed:

```powershell
. "C:\oss-cad-suite\oss-cad-suite\environment.ps1"

# Run core, AXI4, and UART RTL regression suite
powershell -ExecutionPolicy Bypass -File scripts\run_regression.ps1

# Run automated 100-image end-to-end MNIST RTL validation
powershell -ExecutionPolicy Bypass -File scripts\run_mnist_validation.ps1
```

---

## 6. Remaining Validation Scope

- Full 10,000-image MNIST test-set RTL simulation.
- Board-level Nexys A7-100T XDC integration, bitstream generation, and physical UART hardware inference.
- Measured on-board FPGA throughput and power benchmarks.
