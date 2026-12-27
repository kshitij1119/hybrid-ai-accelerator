# Day 15 - 4x4 Weight-Stationary Systolic Array

## 1. Architecture

- Array dimensions: 4x4
- Total PEs: 16
- Dataflow: Weight-stationary
- Activation datatype: Signed INT8
- Weight datatype: Signed INT8
- Product datatype: Signed INT16
- Partial sum datatype: Signed INT32
- Output lanes: 4

## 2. Processing Element

Each PE contains:
- Active INT8 weight register
- Shadow INT8 weight register
- Weight load control
- Weight commit control
- Signed INT8 multiplier
- INT32 partial-sum adder
- Registered partial-sum output
- Valid pipeline register

## 3. Dataflow

- Weights remain stationary inside PEs.
- Activations are broadcast across each PE row.
- Activation inputs are skewed by row.
- Partial sums propagate vertically.
- Each column produces one INT32 output.
- The bottom row generates four partial sums.

## 4. Partial-Sum Equations

For row 0:

P[0,c] = A[0] * W[0,c]

For rows 1 to 3:

P[r,c] = P[r-1,c] + A[r] * W[r,c]

Final output:

C[c] = P[3,c]

## 5. Timing

- Row 0 activation injection: cycle 0
- Row 1 activation injection: cycle 1
- Row 2 activation injection: cycle 2
- Row 3 activation injection: cycle 3
- Partial sums are registered between rows.
- One isolated four-element dot product completes
  at the bottom row after three pipeline advances.

## 6. Numerical Requirements

- Signed multiplication.
- Sign extension of INT16 product to INT32.
- INT32 partial-sum arithmetic.
- No unintended truncation.
- Overflow behavior must be explicitly verified.

## 7. Verification Requirements

- Positive multiplication.
- Negative multiplication.
- Mixed-sign multiplication.
- Zero activation.
- Minimum and maximum INT8 values.
- Weight shadow/active isolation.
- Weight commit.
- Reset.
- Valid-signal alignment.
- Partial-sum correctness.
- Four-column output correctness.

## 8. Integration

The array produces four partial sums per completed K-group.

The accumulator ping-pong banks accumulate these partial sums across K-groups.

Bias is added exactly once per output.

The postprocessing block performs requantization,
rounding, saturation and activation.