# Hybrid GPU-TPU Inspired Programmable AI Hardware Accelerator

A programmable AI inference accelerator built around a 4×4 weight-stationary systolic array, INT8 arithmetic, double-buffered operand storage, and fixed-point post-processing.

The project aims to develop and verify a hardware accelerator for neural-network inference, progressing from a Python reference model to RTL implementation, simulation, synthesis, and performance evaluation.

## Architecture

- 4×4 weight-stationary systolic array (16 processing elements).
- INT8 signed activations and weights.
- INT16 multiplication products.
- INT32 accumulation.
- Separate activation and weight memory read ports.
- Double-buffered activation and weight storage.
- Per-PE active and shadow weight registers.
- INT32 bias support.
- Ping-pong accumulator banks.
- Four-lane post-processing.
- Fixed-point requantization, rounding, saturation, and ReLU.
- Controller FSM and performance monitoring counters.

See `docs/hardware_specification.md` and `docs/architecture.md`.

## Neural Network Workload

The initial inference workload is an MNIST multilayer perceptron:

```text
Input:        784 features
Hidden layer: 64 neurons + ReLU
Output layer: 10 neurons
```

The FP32 model is trained using PyTorch and subsequently quantized to INT8.

### Reference model results

| Metric | Result |
|---|---:|
| FP32 accuracy | 97.40% |
| INT8 fixed-point accuracy | 97.37% |
| Hidden activation type | INT8 |
| Accumulator type | INT32 |
| Weight storage reduction | 75% |

The software reference uses integer accumulation and fixed-point requantization.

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

## Verification

The Python reference model generates expected hardware outputs.

Current software verification includes:

- MAC arithmetic test vectors.
- 4×4 matrix multiplication reference vectors.
- Fixed-point requantization test vectors.
- MNIST input quantization.
- Layer 1 and Layer 2 accumulator references.
- Layer-level INT8 output references.

The ten-image MNIST test-vector validation completed with zero mismatches against the Day 11 reference implementation.

This establishes software-level numerical equivalence. RTL and cycle-level verification remain future implementation tasks.

## Development Environment

- Windows
- Python
- NumPy
- PyTorch
- AMD Vivado
- Yosys
- Verilator
- GTKWave
- Icarus Verilog

## Project Status

Current stage: Software reference model and test-vector generation.

The next implementation stage is RTL development, beginning with the MAC processing element and progressing toward the 4×4 systolic array.

## Scope

This project is inspired by GPU and TPU architectural concepts. It does not claim to implement a complete GPU or TPU.

The implementation focuses on programmable neural-network inference using a systolic array, local operand storage, fixed-point arithmetic, and hardware-oriented verification.