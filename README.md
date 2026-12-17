# Hybrid GPU-TPU Inspired Programmable AI Hardware Accelerator

A programmable neural-network inference accelerator built around a 4×4 weight-stationary systolic array, INT8 arithmetic, double-buffered operand storage, and fixed-point post-processing.

The project progresses from a Python numerical reference model to RTL implementation, simulation, synthesis, and hardware-oriented performance evaluation.

## Architecture

- 4×4 weight-stationary systolic array (16 processing elements).
- Signed INT8 activations and weights.
- INT16 multiplication products and INT32 accumulation.
- Separate activation and weight memory read ports.
- Double-buffered activation and weight storage.
- Active and shadow weight registers per PE.
- INT32 bias support.
- Ping-pong accumulator banks.
- Four-lane post-processing.
- Fixed-point requantization, rounding, saturation, and ReLU.
- Controller FSM and performance-monitoring counters.

See [hardware specification](docs/hardware_specification.md) and [architecture](docs/architecture.md).

## Initial Neural-Network Workload

The first workload is an MNIST multilayer perceptron:

```text
Input:        784 features
Hidden layer: 64 neurons + ReLU
Output layer: 10 logits
```

The model is trained in PyTorch and quantized for integer inference.

| Metric | Result |
|---|---:|
| FP32 test accuracy | 97.40% |
| INT8 fixed-point test accuracy | 97.37% |
| Activation / weight type | INT8 |
| Accumulator type | INT32 |
| Weight storage reduction | 75% |

The INT8 software reference uses integer accumulation and per-channel fixed-point requantization.

## Repository Structure

```text
AI_Accelerator/
├── docs/
│   ├── architecture.md
│   ├── hardware_specification.md
│   ├── day9_stats.md
│   └── test_vectors.md
├── hardware/
│   └── test_vectors/
│       ├── mac/
│       ├── systolic_array/
│       ├── requantization/
│       └── mnist/
├── software/
│   └── mnist/
│       ├── train.py
│       ├── quantize.py
│       ├── bit_exact.py
│       ├── generate_test_vectors.py
│       ├── generate_requant_vectors.py
│       ├── generate_mnist_vectors.py
│       ├── validate_requant_vectors.py
│       └── validate_mnist_vectors.py
└── README.md
```

## Software Verification

Generated reference vectors currently cover:

- MAC arithmetic.
- 4×4 matrix multiplication.
- Fixed-point requantization for both neural-network layers.
- Ten MNIST test images, including quantized inputs, layer accumulators, and layer outputs.

The ten-image MNIST vectors were compared element-by-element against the Day 11 fixed-point reference implementation. All six comparisons passed with zero mismatches (9,230 values total, including labels).

This establishes software-level numerical equivalence for those test cases. It does not establish RTL correctness, cycle-level timing, or systolic-array protocol correctness; those remain to be verified.

See [test-vector documentation](docs/test_vectors.md).

## Development Environment

- Windows
- Python, NumPy, PyTorch
- AMD Vivado
- Yosys
- Verilator
- Icarus Verilog
- GTKWave

## Current Status

**Current stage:** Software reference model and test-vector generation.

**Next stage:** RTL development, beginning with the MAC processing element and progressing toward the 4×4 systolic array.

## Scope

The design is inspired by selected GPU and TPU architectural concepts. It is not a complete GPU or TPU implementation. The focus is a programmable neural-network inference datapath using a systolic array, local operand storage, fixed-point arithmetic, and hardware-oriented verification.
