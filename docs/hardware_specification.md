# Hybrid GPU--TPU-Inspired Programmable AI Hardware Accelerator

## Hardware Specification --- Phase 1

**Status:** Phase 1 architecture baseline\
**Version:** 1.1\
**Target workload:** INT8 inference for an MNIST multilayer perceptron
(MLP)\
**Primary compute block:** 4×4 weight-stationary systolic array\
**Secondary compute block:** Four-lane SIMD post-processing unit

------------------------------------------------------------------------

## 1. Project objective

Design, implement, verify, and evaluate a programmable AI inference
accelerator that combines:

-   A TPU-inspired 4×4 systolic array for matrix multiplication.
-   A GPU-inspired four-lane SIMD unit for vector post-processing.
-   Local activation, weight, bias, and accumulator storage.
-   Independent activation and weight memory read ports.
-   Double-buffered operand storage and per-PE shadow weight registers.
-   A controller that manages tiled matrix operations and data movement.

The initial demonstration workload is an MNIST MLP with dimensions:

\[ 784 `\rightarrow 64`{=tex} `\rightarrow 10`{=tex} \]

This is a **GPU/TPU-inspired educational accelerator**, not an
implementation of a commercial NVIDIA GPU or Google TPU.

## 2. Scope and design principles

### 2.1 Phase 1 scope

Phase 1 includes:

-   INT8 signed activations and weights.
-   INT32 accumulation.
-   4×4 weight-stationary systolic array.
-   Four-lane SIMD post-processing.
-   ReLU and fixed-point requantization.
-   Bias addition.
-   Tiled matrix multiplication.
-   Independent 32-bit activation and weight read ports.
-   Activation and weight ping-pong buffers.
-   Active and shadow weight registers in every PE.
-   Two-bank INT32 accumulator storage.
-   Simple host register interface and performance counters.
-   RTL simulation, verification, synthesis, and FPGA prototyping where
    feasible.

### 2.2 Deferred features

The following are outside the initial Phase 1 scope:

-   Transformer attention and KV-cache support.
-   INT4 arithmetic.
-   GELU/SiLU and advanced activation functions.
-   Structured sparsity support beyond the planned zero-gating
    experiment.
-   Full GPU SIMT execution.
-   Full RISC-V/ARM processor integration.
-   Full AXI DMA subsystem.
-   ONNX compiler or general-purpose neural-network compiler.
-   8×8 or larger systolic arrays.
-   A complete programmable GPU architecture.

## 3. Top-level architecture

The logical data path is:

``` text
                         HOST
                          |
                +---------------------+
                | Register Interface  |
                | + PMU Counters      |
                +----------+----------+
                           |
                    +------v------+
                    | Controller  |
                    | FSM         |
                    +------+------+
                           |
        +------------------+-------------------+
        |                                      |
        |                                      |
  Activation read port                  Weight read port
       32 bits                               32 bits
        |                                      |
  +-----v---------+                      +-----v---------+
  | Activation    |                      | Weight        |
  | Buffer        |                      | Buffer        |
  | 2 x 16 bytes  |                      | 2 x 16 bytes  |
  +-----+---------+                      +-----+---------+
        |                                      |
  +-----v---------+                      | Bias Buffer   |
  | Row Skew      |                      | 16 bytes      |
  +-----+---------+                      +---------------+
        |                                      |
        +------------------+-------------------+
                           |
                  +--------v---------+
                  | 4 x 4 Systolic   |
                  | Array            |
                  | Weight-stationary|
                  | Active + shadow  |
                  | weight registers |
                  +--------+---------+
                           |
                  INT32 partial sums
                  with output metadata
                           |
                  +--------v---------+
                  | Accumulator      |
                  | Ping-pong banks  |
                  | 2 x 64 bytes     |
                  +--------+---------+
                           |
                  +--------v---------+
                  | Post-processing  |
                  | 4 SIMD lanes     |
                  | Bias, requantize,|
                  | saturate, ReLU   |
                  +--------+---------+
                           |
                     Output write
                           |
                         MEMORY
```

This is a logical block diagram. Exact PE wiring, skew delays,
output-coordinate timing, and cycle-level control are defined and
verified during RTL development.

## 4. Compute architecture

### 4.1 Systolic array

-   Dimensions: 4 rows × 4 columns.
-   Number of processing elements (PEs): 16.
-   Dataflow: weight-stationary.
-   Operand precision: signed INT8.
-   Product precision: signed INT16.
-   Accumulation precision: signed INT32.
-   Each PE performs multiply-accumulate (MAC) operations.

The basic operation is:

\[ ACC\_{`\text{next}`{=tex}} = ACC\_{`\text{current}`{=tex}} + A
`\times `{=tex}W \]

The theoretical peak is 16 MAC operations per cycle when all 16 PEs are
active and supplied with valid operands. This is a peak-rate
calculation, not a guarantee of sustained throughput.

### 4.2 Weight-stationary operation

Each PE retains its active weight locally while activation values are
streamed through the array. This allows weight reuse and reduces
repeated weight transfers.

The architecture includes two levels of weight staging:

1.  **Memory-side weight buffer:** Two 16-byte banks. One bank can
    supply the array while the other receives the next weight tile.
2.  **Per-PE active and shadow weight registers:** Each PE has an active
    weight register used by the current computation and a shadow
    register for staging the next weight.

The controller may exchange active and shadow weights only when the old
active weights are no longer required by in-flight operations. The exact
safe-swap condition must be verified in the cycle schedule and RTL.

The memory-side double buffer and PE shadow registers serve different
staging points. Both are retained in the Phase 1 baseline; their
bandwidth benefit and implementation cost will be measured.

### 4.3 Activation skew

Activation values are delayed as required so that operands arrive at the
intended PEs in the correct cycles. The exact row-skew schedule and PE
mapping are established during the input-skew implementation and
verified against a software golden model.

## 5. Memory system and buffers

### 5.1 Independent read ports

The design uses two independent memory read ports:

  Port                       Width Intended consumer
  ---------------------- --------- -------------------
  Activation read port     32 bits Activation buffer
  Weight read port         32 bits Weight buffer

Each port transfers one 32-bit word per cycle when continuously granted:

\[ 32`\text{ bits}`{=tex} = 4`\text{ bytes}`{=tex} \]

The ports are independent so activation and weight transfers can occur
simultaneously without contending for one shared read port.

The nominal transfer time for a 16-byte tile on one port is:

\[ 16`\text{ bytes}`{=tex} / 4`\text{ bytes per cycle}`{=tex} =
4`\text{ cycles}`{=tex} \]

This is a bandwidth calculation under continuous, stall-free service.
Actual schedules must account for memory latency, arbitration, and any
additional transfers. The controller must tolerate stalls; a four-cycle
pass interval is a target schedule to validate, not an unconditional
guarantee.

The output write path is shown separately as a logical path. Its exact
protocol, width, and arbitration are to be specified when the external
memory interface is implemented.

### 5.2 Activation buffer

-   Organization: two banks, 16 bytes per bank.
-   Total capacity: 32 bytes.
-   Element type: signed INT8.
-   Each bank holds one 4×4 activation tile (16 INT8 values).
-   Intended use: one bank supplies the current tile while the other can
    receive the next tile.
-   The controller swaps banks at a safe pass boundary.

### 5.3 Weight buffer

-   Organization: two banks, 16 bytes per bank.
-   Total capacity: 32 bytes.
-   Element type: signed INT8.
-   Each bank holds one 4×4 weight tile (16 INT8 values).
-   Intended use: one bank supplies/stages the current weight tile while
    the other can receive the next tile.
-   The controller swaps banks only when the destination and source
    banks are safe to reuse.

### 5.4 Per-PE weight registers

Each of the 16 PEs contains:

-   One active signed INT8 weight register.
-   One shadow signed INT8 weight register.

Total storage:

\[ 16 `\times 2`{=tex} `\times 8`{=tex} = 256`\text{ bits}`{=tex} \]

The shadow register stages a replacement weight without overwriting the
active weight currently needed by the array. The active/shadow swap must
be coordinated with the lifetime of in-flight activations and results.

### 5.5 Bias buffer

-   Capacity: 16 bytes.
-   Element type: INT32.
-   Holds four bias values.
-   Bias values are supplied through the weight-side memory path unless
    the implemented interface defines another source.
-   Bias values are associated with the output channels currently being
    post-processed.

### 5.6 Accumulator ping-pong buffer

-   Two banks.
-   Each bank: 64 bytes.
-   Element type: signed INT32.
-   Each bank stores sixteen INT32 values, corresponding to one 4×4
    output tile.
-   Total capacity: 128 bytes.

The accumulator banks support overlap between computation and
post-processing:

-   One bank accumulates the current output tile.
-   The other bank can be drained by the post-processing unit after its
    tile is complete.
-   The controller swaps bank roles only when ownership and in-flight
    results are accounted for.

Each result travelling from the systolic array to the accumulator must
carry sufficient metadata, including:

-   Destination output row and column (or equivalent bank index).
-   Accumulator bank tag.
-   First-partial-sum / overwrite indication versus subsequent
    accumulation indication.
-   Valid indication.

A global bank-select signal alone is insufficient if outputs from two
tiles can be in flight during a bank transition. The bank tag must
travel with each result and be used at the accumulator write stage.

For each output element:

-   First K-slice partial sum: overwrite/initialize that accumulator
    entry.
-   Subsequent K-slice partial sums: add to the existing INT32 value.
-   After the final K slice: mark the output tile ready for
    post-processing.

A bank must not be reused until its previous contents have been safely
drained or otherwise retired. Per-element first-write control prevents
stale values from a previous use from contaminating a new accumulation.

## 6. Matrix operation and tiling

The accelerator computes:

\[ C\_{M`\times `{=tex}N} = A\_{M`\times `{=tex}K}
`\times `{=tex}W\_{K`\times `{=tex}N} \]

The 4×4 array operates on 4×4 tiles. The controller manages three
dimensions:

-   M loop: output-row tiles.
-   N loop: output-column tiles.
-   K loop: reduction-dimension tiles.

For each output tile, the K dimension is processed in slices of four
elements. Partial INT32 results from successive K slices are accumulated
in the accumulator bank.

For the first MLP layer:

\[ 784 / 4 = 196 \]

Thus, each 4-wide output reduction requires 196 K slices when K=784 and
no padding is needed.

The final K slice may require masking or padding when a workload's K
dimension is not divisible by four. The implementation must define how
invalid lanes are prevented from contributing to the sum.

## 7. Systolic output handling

The current architecture expects up to four INT32 partial-sum values per
cycle at the selected array output edge during the relevant output
phase.

These values may correspond to different output coordinates because of
the systolic skew and timing. They must not be assumed to be four
consecutive values in one row.

The output mapping is defined by the PE schedule. Each emitted value is
routed using its associated output coordinates and bank tag.

The expected output width and timing are architectural targets to verify
against the implemented PE mapping. The exact cycle-by-cycle schedule is
not considered proven until simulation confirms it.

## 8. Post-processing and quantization

The post-processing unit has four lanes to process four output values in
parallel.

For each INT32 accumulator result, the logical processing sequence is:

1.  Add INT32 bias, when enabled.
2.  Apply fixed-point requantization using the configured multiplier and
    shift.
3.  Apply the specified rounding rule.
4.  Add the output zero-point, if the quantization scheme uses one.
5.  Apply ReLU when enabled.
6.  Saturate to the signed INT8 range.

Signed INT8 range:

\[ -128 `\leq `{=tex}x `\leq 127`{=tex} \]

The exact fixed-point multiplier representation, rounding rule, shift
convention, zero-point handling, and overflow behavior must be specified
consistently in the software golden model and RTL. They must not be left
to implementation-dependent defaults.

The post-processing unit writes the resulting INT8 outputs to the output
memory path. The SIMD unit may also support basic vector operations such
as VADD; additional operations are optional and must not delay the core
inference path.

## 9. Controller and host interface

### 9.1 Controller FSM

The controller coordinates:

-   Idle and command acceptance.
-   Activation tile loading.
-   Weight tile loading.
-   PE shadow-weight staging and safe swapping.
-   Activation bank selection and swapping.
-   Row-skew and systolic-array execution.
-   M, N, and K tile loops.
-   Output-coordinate and bank-tag tracking.
-   Accumulator first-write versus accumulate control.
-   Accumulator bank ownership and safe swapping.
-   Post-processing and output writes.
-   Completion and error/status reporting.

The controller must support stalls from memory or downstream
backpressure. It must not advance a dependent operation merely because a
nominal cycle count has elapsed; it must use valid/ready or equivalent
completion conditions.

### 9.2 Host register interface

A simple register interface is used initially. It should provide, at
minimum:

-   Start control.
-   Busy/done status.
-   Input, weight, bias, and output base addresses or equivalent memory
    descriptors.
-   M, N, and K dimensions.
-   Relevant quantization parameters.
-   ReLU enable.
-   Error/status flags.

A full AXI4-Lite register interface and AXI4-Stream/DMA data movement
are not required for the initial functional prototype unless separately
scheduled.

### 9.3 Performance monitoring unit (PMU)

The PMU should count:

-   Total execution cycles.
-   Active systolic-array cycles.
-   Stall cycles.
-   Number of MAC operations.
-   Optionally, activation/weight load cycles and post-processing
    cycles.

The counters will support utilization and throughput analysis.

## 10. Verification strategy

Verification proceeds incrementally:

1.  MAC unit against a Python reference.
2.  PE behavior and active/shadow weight handling.
3.  2×2 systolic array.
4.  4×4 systolic array.
5.  Input skew and output-coordinate mapping.
6.  Partial-sum accumulation across K slices.
7.  Buffer swapping and bank ownership.
8.  Independent activation/weight port operation and stall behavior.
9.  Post-processing bit-exact comparison.
10. Full MLP layer and end-to-end inference comparison.

Required corner cases include:

-   Zero operands.
-   Maximum and minimum signed INT8 values.
-   Positive and negative accumulation.
-   Accumulator overflow policy.
-   Non-multiple-of-four dimensions.
-   Back-to-back operations.
-   Memory stalls and backpressure.
-   Bank transitions with in-flight results.
-   First-write behavior and stale-bank prevention.
-   Weight swaps while prior operations are in flight.

A Python/NumPy golden model will define the exact integer arithmetic and
quantization behavior. RTL results must be compared against it.

## 11. Performance metrics

Theoretical peak compute rate:

\[ `\text{Peak MAC/s}`{=tex} = 16 `\times `{=tex}f \]

where (f) is the clock frequency in cycles per second, assuming one MAC
per PE per cycle.

If reporting operations per second with one multiply and one addition
counted as two operations:

\[ `\text{Peak OPS}`{=tex} = 2 `\times 16`{=tex} `\times `{=tex}f \]

Reports must state whether they use MAC/s or operations/s.

Measured performance must include actual cycle counts, stalls, and
utilization. Theoretical peak must not be presented as measured
throughput.

## 12. FPGA and ASIC evaluation

### FPGA

The intended FPGA prototype is a Xilinx Artix-7 board such as the Nexys
A7, subject to board availability and implementation constraints.

Report relevant resources such as:

-   LUTs.
-   Flip-flops.
-   BRAM.
-   DSP blocks.
-   Achieved clock frequency.
-   Timing slack.

### ASIC experiment

An ASIC implementation experiment may use Yosys and an OpenLane/OpenROAD
flow with a suitable open PDK such as SKY130, subject to tool
compatibility and successful physical-design execution.

Report:

-   Synthesized cell area.
-   Core area and utilization.
-   Timing.
-   Power estimates, clearly identifying the estimation method.
-   DRC/LVS status where the flow supports them.

FPGA resource counts and ASIC standard-cell area are different metrics
and must not be compared as if they were the same quantity.

## 13. Design assumptions and items to validate

The following are fixed architectural choices:

-   4×4 weight-stationary array.
-   INT8 operands and INT32 accumulation.
-   Separate 32-bit activation and weight read ports.
-   Two 16-byte activation banks.
-   Two 16-byte weight banks.
-   Active and shadow INT8 weight registers in every PE.
-   16-byte INT32 bias buffer.
-   Two 64-byte INT32 accumulator banks.
-   Four-lane post-processing.
-   Per-result output-coordinate and accumulator-bank metadata.
-   First-partial-sum overwrite and subsequent accumulation.
-   M/N/K tile-loop control.

The following are implementation details that must be verified rather
than assumed:

-   Exact PE operand and partial-sum routing.
-   Row-skew schedule.
-   Exact latency and initiation interval.
-   Whether the proposed four-cycle pass cadence is sustainable under
    memory timing.
-   Safe active/shadow weight swap timing.
-   Safe accumulator-bank swap and drain timing.
-   Exact output-edge mapping and number of valid outputs per cycle.
-   Memory write-port protocol and bandwidth.
-   Fixed-point requantization details.

These validation items do not require changing the block-level
architecture unless simulation or synthesis demonstrates a correctness
or feasibility problem.

## 14. Phase 1 completion criteria

Phase 1 is successful when:

-   The 4×4 array computes tiled matrix multiplication correctly.
-   INT32 partial sums are accumulated correctly across all K slices.
-   Independent activation and weight read ports operate correctly.
-   Buffer swaps preserve data under both normal operation and stalls.
-   Per-PE shadow weight staging does not corrupt in-flight computation.
-   Accumulator bank tags and first-write control prevent cross-tile
    corruption.
-   Post-processing matches the bit-exact software reference.
-   The MNIST MLP can execute through the accelerator model with
    measured accuracy.
-   Synthesis and implementation results are documented honestly.
-   The repository contains reproducible instructions, tests, and
    measured results.

------------------------------------------------------------------------

**Specification note:** This document freezes the Phase 1 block-level
architecture. It does not claim that all cycle-level scheduling
assumptions have already been proven. Those are verified during the
corresponding RTL and testbench stages.
