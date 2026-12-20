# Day 18 — Systolic Array Stress Verification

## Objective
Stress-test the 4x4 weight-stationary systolic array using 128 consecutive transactions.

## Test Configuration
- 16 processing elements
- Signed INT8 activations
- Signed INT8 weights
- INT32 partial sums
- Four output lanes
- 128 input transactions

## Results

| Test | Result |
|---|---|
| Reset | PASS |
| Sixteen signed weights loaded and committed | PASS |
| 128 transactions accepted | PASS |
| 512 output values matched | PASS |
| No dropped or duplicated transactions | PASS |
| Output ordering and latency | PASS |

## Summary
- Transactions accepted: 128
- Transactions received: 128
- Output values verified: 512
- Dropped transactions: 0
- Duplicated transactions: 0

## Conclusion
The systolic array passed the 128-transaction stress test. All four output lanes matched the independently calculated expected values for every transaction.

This establishes functional correctness for the tested workload. It does not establish FPGA timing closure or physical performance.
