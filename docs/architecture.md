# Accelerator Architecture

## 1. Overview

The accelerator combines a TPU-inspired 4x4
weight-stationary systolic array with a GPU-inspired
four-lane SIMD processing unit.

## 2. Major Components

1. Main Controller / FSM
2. Activation Buffer: 4 KB
3. Weight Buffer: 4 KB
4. Accumulator Buffer: 128 Bytes
5. Parameter Buffer
6. 4x4 Systolic Array
7. Four-Lane SIMD Unit
8. Post-Processing Unit

## 3. Data Formats

- Activations: Signed INT8
- Weights: Signed INT8
- Products: Signed INT16
- Accumulators: Signed INT32
- Final outputs: Signed INT8

## 4. Matrix Engine

- Array dimensions: 4x4
- Number of PEs: 16
- Dataflow: Weight-stationary
- Operation: Multiply-Accumulate
- Peak theoretical throughput: 16 MAC/cycle

## 5. Memory Organization

- Activation buffer: 2 banks, 2 KB each
- Weight buffer: 2 banks, 2 KB each
- Accumulator buffer: 2 banks, 64 bytes each

## 6. Execution Flow

1. Receive command.
2. Load weights.
3. Load activations.
4. Execute matrix multiplication.
5. Transfer results to accumulator.
6. Perform requantization.
7. Execute SIMD operation.
8. Store output.
9. Signal completion.

## 7. Verification

Python golden model, Icarus Verilog,
cocotb, Verilator, and Yosys.




 act mem port --32b--> [act_buffer 2x16B] --1 word/cycle--> [row skew] --+
                                                                          v
 wgt mem port --32b--> [weight_buffer 2x16B] --row load--> +---------------------+
   (also bias)         [bias buf 16B]                      |  4x4 systolic array |
                                                           |  (weight-stationary)|
                                                           +----------+----------+
                                                                      | 4 partial sums/cycle (south edge)
                                                                      v
                                          [acc_pingpong: bank A | bank B]  (accumulate at index (b,c))
                                                                      |  finished bank, 1 row/cycle
                                                                      v
                                                        [postproc, 4 lanes] --> write port --> memory
 host --> [reg_if + PMU counters] <--> [controller FSM: K-loop, N-loop, bank swap, buffer swap]