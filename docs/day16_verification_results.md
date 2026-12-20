# Day 16 — Systolic Array Verification Results

## Objective

Harden the functional verification of the 4x4 weight-stationary systolic array without changing the RTL architecture.

## Verification Environment

- Simulator: Icarus Verilog
- RTL lint: Verilator
- Array dimensions: 4x4 (16 processing elements)
- Activation datatype: signed INT8
- Weight datatype: signed INT8
- Partial sum datatype: signed INT32

## Test Results

| Test | Description | Result |
|---|---|---|
| 1 | INT8 minimum boundary: -128 x -128 | PASS |
| 2 | INT8 maximum boundary: +127 x +127 | PASS |
| 3 | Valid gaps and recovery after idle cycles | PASS |
| 4 | Eight consecutive transactions, no dropped outputs, correct ordering | PASS |
| 5 | Reset during computation and in-flight transaction flushing | PASS |
| 6 | Weight shadow/active isolation, commit, and updated-weight computation | PASS |

## Important Verification Findings

- Signed INT8 boundary multiplication works correctly.
- The array preserves transaction ordering during consecutive inputs.
- Invalid cycles do not produce new valid outputs.
- Output data remains stable during tested invalid gaps.
- Synchronous reset clears the pipeline and prevents stale outputs.
- Shadow weights can be updated without changing active weights.
- Committing shadow weights updates the active weights used for subsequent computation.

## Limitations

- The current array does not implement ready/valid backpressure.
- Weight updates must be coordinated with the controller so that in-flight computations are not unintentionally interrupted.
- INT32 accumulator overflow detection and saturation are not implemented.
- These tests establish functional behavior for the tested cases; they do not establish timing closure or FPGA resource utilization.

## Conclusion

Day 16 functional verification passed. The 4x4 systolic array passed the boundary, valid-gap, consecutive-transaction, reset, and weight-stationarity tests.

RTL architecture was not modified during this verification-hardening stage.
