# Day 17 — Systolic Array Timing and Throughput Verification

## Objective

Verify cycle-level timing, pipeline latency, output alignment, and sustained throughput of the 4x4 weight-stationary systolic array.

## Verification Environment

- Simulator: Icarus Verilog
- Array: 4x4 (16 processing elements)
- Activation: Signed INT8
- Weight: Signed INT8
- Partial sum: Signed INT32
- Simulation clock period: 10 ns

## Test Results

| Test | Description | Result |
|---|---|---|
| 1 | Reset initialization | PASS |
| 2 | Isolated transaction latency | PASS |
| 2 | Four output lane correctness | PASS |
| 3 | Pipeline idle-gap behavior | PASS |
| 4 | Twelve consecutive transactions | PASS |
| 4 | No dropped or duplicated outputs | PASS |
| 4 | Transaction ordering | PASS |
| 4 | One output per cycle after pipeline fill | PASS |

## Measured Simulation Results

- Total transactions accepted: 13
- Total transactions received: 13
- Transactions lost: 0
- Duplicate outputs: 0
- Ordering errors: 0
- Tested isolated transaction latency: 3 clock advances
- Sustained throughput: 1 transaction per cycle after pipeline fill

## Architectural Significance

The verification demonstrates that the systolic array can process consecutive input transactions while maintaining output ordering and four-lane alignment.

The measured throughput is a functional simulation result, not a post-synthesis FPGA frequency measurement.

## Limitations

- No FPGA timing closure has been performed.
- No physical operating frequency has been established.
- Buffer, accumulator-bank, and controller integration remain future milestones.
- Verification covers the tested transaction patterns, not every possible input sequence.

## Conclusion

Day 17 timing and throughput simulation passed. The array demonstrated the expected tested latency and sustained one-result-per-cycle behavior under continuous input.
