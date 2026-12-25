# Hybrid GPU/TPU-Inspired Programmable AI Hardware Accelerator

A hardware-oriented neural-network inference accelerator built around a 4×4 weight-stationary systolic array, INT8 operands, INT32 accumulation, double-buffered tile storage, and four-lane fixed-point post-processing.

The project progresses from a bit-exact Python reference model to RTL modules, integrated simulation, and eventual FPGA evaluation. GPU/TPU-inspired describes the architectural ideas; this is not a general-purpose GPU or a complete TPU.

## Current status

**Completed**
- Python MNIST MLP training, INT8 quantization, and bit-exact fixed-point reference.
- RTL MAC processing elements and 4×4 weight-stationary systolic array.
- Activation, weight, and accumulator buffers with control logic.
- Four-lane SIMD post-processing with bias, fixed-point requantization, rounding, saturation, and optional ReLU.
- K-tile accumulation and streaming accelerator integration.
- Layer-level MNIST hardware simulations.
- End-to-end RTL simulation on 100 selected MNIST test images: **100 verified, 0 failed**, using the automated validation script.

**Not yet demonstrated**
- Full 10,000-image MNIST test-set accuracy measured through RTL.
- FPGA synthesis, place-and-route, timing closure, resource utilization, or bitstream execution on the Nexys A7.
- Measured clock frequency, power, throughput on FPGA, or performance/energy improvement over a CPU/GPU.

The 100/100 result is a functional simulation pass rate for the selected validation subset. It is **not** a claim of 100% MNIST classification accuracy.

## Architecture

- 4×4 weight-stationary systolic array (16 processing elements).
- Signed INT8 activations and weights.
- Signed INT16 multiplication products and signed INT32 accumulation.
- Separate activation and weight input paths.
- Activation buffer: two banks × 16 bytes = 32 bytes total.
- Weight buffer: two banks × 16 bytes = 32 bytes total.
- Bias buffer: 16 bytes (four INT32 values).
- Accumulator buffer: two banks × 16 INT32 entries = 128 bytes total.
- Per-PE active and shadow weight registers.
- Four-lane SIMD post-processing and fixed-point requantization.
- Streaming K-tile execution for matrices larger than one tile.

The small operand buffers hold tiles, not complete MNIST layers. Larger vectors and matrices are processed as a sequence of K tiles.

See [docs/architecture.md](docs/architecture.md) and [docs/hardware_specification.md](docs/hardware_specification.md).

## Workload and reference results

The initial workload is an MNIST multilayer perceptron:

    Input:        784 features
    Hidden layer: 64 neurons + ReLU
    Output layer: 10 classes

| Metric | Result |
|---|---:|
| FP32 software reference accuracy | 97.40% |
| INT8 bit-exact software reference accuracy | 97.37% |
| End-to-end RTL simulation subset | 100 / 100 images verified |

The first two accuracy values are software-model results. The 100-image figure is the number of images whose expected layer outputs and final inference path passed the RTL testbench; it is not the model's classification accuracy.

## Repository layout

- hardware/rtl/ — synthesizable RTL modules.
- hardware/tb/ — Verilog testbenches, including end-to-end MNIST validation.
- hardware/test_vectors/ — reference and simulation vectors.
- software/mnist/ — training, quantization, reference, and vector-export scripts.
- scripts/run_mnist_validation.ps1 — automated 100-image end-to-end simulation.
- docs/ — architecture, hardware specification, and verification records.

## Run the 100-image end-to-end simulation

On Windows, from the repository root, with Python and OSS CAD Suite installed:

    . "C:\oss-cad-suite\oss-cad-suite\environment.ps1"
    powershell -ExecutionPolicy Bypass -File scripts\run_mnist_validation.ps1

The script exports image-specific vectors, compiles the RTL testbench, runs the selected images, and writes logs and a CSV summary under logs\mnist_100\. Generated logs are local validation artifacts and are excluded from Git.

The software environment used during development includes Python, NumPy, PyTorch, Icarus Verilog, Yosys, Verilator, and GTKWave. Exact versions may differ by machine.

## Scope and next engineering milestones

This is an RTL simulation-verified prototype, not yet an FPGA-validated accelerator. The next milestones are:
1. Run lint and synthesis on the integrated top-level design.
2. Resolve synthesis warnings and confirm inferred memories and arithmetic.
3. Integrate the design with the selected Nexys A7 board variant and its clock/reset/I/O constraints.
4. Run implementation, inspect timing and resource reports, and generate a bitstream.
5. Validate inference on the physical FPGA and report measured results.

Performance, area, power, and FPGA operating frequency should be reported only after measurement.
