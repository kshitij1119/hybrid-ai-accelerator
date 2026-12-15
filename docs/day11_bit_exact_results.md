# Day 11 - Fixed-Point INT8 Reference Model

## Objective

Implement an integer-only inference reference for the MNIST MLP, including INT8 matrix operands, INT32 accumulation, Q31 fixed-point requantization, ties-away-from-zero rounding, ReLU, and INT8 saturation.

## Model

- Architecture: 784 -> 64 -> 10
- Dataset: MNIST
- Input, weights, hidden activations, and final logits: INT8
- Accumulators: INT32
- Requantization: Q31 multiplier and integer shift
- Rounding: nearest, ties away from zero

## Accuracy

| Model | Test accuracy |
|---|---:|
| FP32 baseline | 97.40% |
| Day 10 INT8 (percentile scale) | 97.38% |
| Day 10 INT8 (maximum scale) | 97.41% |
| Day 11 fixed-point INT8 | **97.37%** |

The Day 11 result is 0.03 percentage points below the FP32 baseline.

## Accumulator ranges

Measured accumulator ranges during the tested inference workload:

| Layer | Minimum | Maximum |
|---|---:|---:|
| Layer 1 (784 -> 64) | -825720 | 696537 |
| Layer 2 (64 -> 10) | -45041 | 29843 |

Both measured ranges fit within signed INT32. This validates the selected accumulator width for the tested MNIST workload; it is not a proof for every possible input combination.

## Saturation

| Quantity | Saturation |
|---|---:|
| Hidden activation | 0.000781% |
| Output | 0.001000% |

Observed output ranges:

- Hidden INT8 activations: 0 to 127
- Final INT8 logits: -127 to 84

## Requantization verification

The positive and negative rounding test passed.

Expected and actual values:

```text
Expected: [0, 0, 0, 1, -1, 13, -13, 12500, -12500]
Actual:   [0, 0, 0, 1, -1, 13, -13, 12500, -12500]
```

This verifies the implemented positive and negative ties-away-from-zero test cases.

## Exported artifact

- `model/mlp_int8_bitexact.npz`

The generated NPZ file is a local model artifact and is not included in this source-code commit.

## Hardware verification status

This software model is the arithmetic reference for upcoming RTL work. Full hardware bit-exactness remains to be established by RTL comparison. The RTL must match the software reference's signed multiplication, INT32 accumulation, Q31 multiplier/shift, rounding, ReLU, and saturation behaviour.

## Execution

Run from the repository root:

```powershell
python software\mnist\bit_exact.py
```
