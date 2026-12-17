# Hardware Test Vectors

## 1. Purpose

This directory contains software-generated reference vectors for verifying the AI accelerator hardware.

The vectors are generated using the Python reference implementation and are intended to serve as expected inputs and outputs during RTL simulation.

All hexadecimal files use one value per line.

Signed values use two's-complement representation.

## 2. Directory Structure

```text
hardware/test_vectors/
├── mac/
├── systolic_array/
├── requantization/
└── mnist/
```

## 3. MAC Test Vectors

Directory: `hardware/test_vectors/mac/`

| File | Description | Width |
|---|---|---:|
| activation.hex | Four signed activation values | 8 bits |
| weight.hex | Four signed weight values | 8 bits |
| bias.hex | Initial accumulator bias | 32 bits |
| expected_accumulator.hex | Expected MAC result | 32 bits |

Reference test:

- Activations: [12, -7, 25, -16]
- Weights: [3, 5, -2, 4]
- Bias: 100
- Expected accumulator: -13

## 4. Systolic Array Test Vectors

Directory: `hardware/test_vectors/systolic_array/`

| File | Description | Width |
|---|---|---:|
| activation_tile.hex | 4×4 activation matrix | 8 bits |
| weight_tile.hex | 4×4 weight matrix | 8 bits |
| expected_output_tile.hex | Expected matrix multiplication output | 32 bits |

The expected output represents the mathematical 4×4 matrix multiplication.

These vectors do not yet verify cycle-by-cycle weight-stationary dataflow, skewing, or pipeline latency.

## 5. Requantization Test Vectors

Directory: `hardware/test_vectors/requantization/`

Layer 1 and Layer 2 have separate test-vector files.

| File | Description |
|---|---|
| layer1_accumulator.hex | Layer 1 accumulator test inputs |
| layer1_multiplier.hex | Layer 1 Q31 multipliers |
| layer1_shift.hex | Layer 1 right-shift values |
| layer1_expected.hex | Expected Layer 1 INT8 outputs |
| layer2_accumulator.hex | Layer 2 accumulator test inputs |
| layer2_multiplier.hex | Layer 2 Q31 multipliers |
| layer2_shift.hex | Layer 2 right-shift values |
| layer2_expected.hex | Expected Layer 2 INT8 outputs |

Test coverage:

- 448 Layer 1 cases.
- 70 Layer 2 cases.
- 518 total cases.

The accumulator test values include measured layer-level extrema and selected stress values. They are not all individual accumulators observed during MNIST inference.

The reference arithmetic uses nearest rounding with ties away from zero.

Layer 1 applies ReLU and saturates to [0,127].

Layer 2 preserves negative values and saturates to [-127,127].

Software validation completed with zero mismatches.

## 6. MNIST Test Vectors

Directory: `hardware/test_vectors/mnist/`

The dataset contains ten MNIST test images.

| File | Description | Width |
|---|---|---:|
| input_images.hex | Quantized image pixels | 8 bits |
| labels.hex | Expected class labels | 8 bits |
| layer1_accumulator.hex | Layer 1 INT32 accumulators | 32 bits |
| layer1_output.hex | Layer 1 quantized outputs | 8 bits |
| layer2_accumulator.hex | Layer 2 INT32 accumulators | 32 bits |
| layer2_output.hex | Final quantized logits | 8 bits |

Expected vector counts:

| Data | Number of values |
|---|---:|
| Input images | 7,840 |
| Layer 1 accumulators | 640 |
| Layer 1 outputs | 640 |
| Layer 2 accumulators | 100 |
| Layer 2 outputs | 100 |
| Labels | 10 |

The MNIST vectors were compared element by element against the Day 11 fixed-point reference implementation.

Result: all six comparisons passed with zero mismatches.

## 7. Validation Status

| Test category | Status |
|---|---|
| MAC reference generation | Complete |
| Systolic matrix reference generation | Complete |
| Requantization vector validation | Passed |
| MNIST input validation | Passed |
| Layer 1 accumulator validation | Passed |
| Layer 1 output validation | Passed |
| Layer 2 accumulator validation | Passed |
| Layer 2 output validation | Passed |
| RTL verification | Pending |

## 8. Hardware Verification Usage

During RTL development:

1. Load the input vectors into the appropriate testbench memories.
2. Apply inputs using the specified hardware interface.
3. Capture valid hardware outputs.
4. Compare the captured values against the expected reference vectors.
5. Report mismatches, overflow, invalid timing, or unexpected stalls.

Numerical equivalence and cycle-level protocol correctness must be verified separately.