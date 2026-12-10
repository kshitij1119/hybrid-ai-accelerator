# Hardware Specification
## Hybrid GPU–TPU-Inspired Programmable AI Hardware Accelerator

**Document status:** Phase 1 baseline specification  
**Roadmap:** 10 weeks / 60 days  
**Initial target:** FPGA prototype, followed by a SKY130 ASIC-flow experiment  
**Primary workload:** INT8 inference for a small MNIST multilayer perceptron

---

## 1. Project objective

Design, implement, verify, and evaluate a small programmable AI hardware accelerator that combines:

- A TPU-inspired systolic array for matrix multiplication.
- A GPU-inspired four-lane SIMD unit for vector and post-processing operations.
- On-chip activation, weight, parameter, and accumulator storage.
- An FSM-based controller.
- Fixed-point INT8 inference with INT32 accumulation.

The design is an educational/research prototype inspired by accelerator architectures. It is **not** a literal implementation of a commercial GPU or TPU.

The Phase 1 priority is a working, bit-exact, verified 4×4 accelerator. Advanced features are deferred until the baseline is complete.

---

## 2. Phase 1 architecture at a glance

| Block | Phase 1 specification |
|---|---|
| Matrix engine | 4×4 weight-stationary systolic array |
| Processing elements | 16 |
| Activation format | Signed INT8 |
| Weight format | Signed INT8 |
| Product format | Signed INT16 |
| Accumulation format | Signed INT32 |
| SIMD unit | Four lanes |
| Initial SIMD operations | ReLU and vector addition (VADD) |
| Additional basic operations | VSUB and VMUL, if schedule and verification permit |
| Activation storage | 4 KiB total, two 2 KiB banks |
| Weight storage | 4 KiB total, two 2 KiB banks |
| Accumulator storage | 128 bytes total, two 64-byte banks |
| Parameters | Small bias/scale register file |
| Dataflow | Weight-stationary |
| Input alignment | Diagonal input skew at the west edge of the array |
| Post-processing | Bias addition, fixed-point requantization, rounding, zero-point adjustment, INT8 saturation, optional ReLU |
| Control | FSM-based command/register controller |
| Initial interface | Simple internal register interface |
| Verification | Python golden model, Icarus Verilog, cocotb; Verilator lint |
| Synthesis | Yosys |
| FPGA target | Nexys A7, subject to board/resource availability |
| ASIC experiment | SKY130 flow, subject to a compatible tool environment |

**Capacity convention:** 4 KiB activation and weight capacities are total capacities per buffer, divided into two 2 KiB banks each. The accumulator capacity is 128 bytes total, divided into two 64-byte banks. Capacities should be Verilog parameters, with these values as defaults.

---

## 3. Systolic matrix engine

### 3.1 Array configuration

- Array dimensions: 4 rows × 4 columns.
- Total processing elements: 16.
- Each PE performs an INT8 × INT8 multiply and accumulates the product into a signed INT32 partial sum.
- The initial dataflow is weight-stationary.
- Input activation values are skewed diagonally at the west edge so operands reach the appropriate PEs on the required cycles.
- Partial sums are accumulated within the PE datapath and transferred to the accumulator storage when required by the tile schedule.

The array's theoretical peak is **16 MAC operations per cycle**, assuming all PEs are active and supplied with valid operands without stalls. This is a theoretical ceiling, not a measured throughput result.

At an illustrative 50 MHz clock:

- 16 MAC/cycle × 50 million cycles/second = 800 million MAC/s.
- If one MAC is counted as one multiplication plus one addition, this is 1.6 GOPS peak.

The 50 MHz value is an initial FPGA design target for planning and measurement, not a guaranteed achieved clock frequency.

### 3.2 Processing element (PE)

A PE is expected to contain:

- A signed 8-bit weight register.
- Activation input and forwarding path.
- Signed multiplication logic.
- A signed 32-bit accumulator.
- Enable/clear or initialization control as required by the chosen schedule.
- Valid/control handling needed to prevent accumulation on invalid cycles.

Conceptual operation:

\[
ACC_{next} = ACC + (Activation \times Weight)
\]

The signed 8-bit product fits in a signed 16-bit result. The product must be sign-extended before addition to the signed 32-bit accumulator.

The exact PE ports, pipeline boundaries, reset behavior, and accumulator-clear protocol will be specified during the RTL design stage.

### 3.3 Weight-stationary dataflow

Weights are loaded into PE-local registers and held there while activation values move through the array. Partial sums are accumulated as the required operand pairs meet.

The detailed cycle schedule, skew registers, valid propagation, and output-drain behavior must be documented and verified before the 4×4 array is considered complete.

### 3.4 Tiling

The array computes 4×4 output tiles. Larger matrix dimensions are handled by tiling across M, N, and K dimensions.

For a reduction dimension K larger than four, partial results must be preserved and accumulated across successive K tiles. The accumulator buffer is responsible for retaining tile-level partial/final results as directed by the controller; PE-local accumulators alone are not sufficient to retain an entire larger output matrix across all tile operations.

---

## 4. Memory subsystem

### 4.1 Activation buffer

- Default total capacity: 4 KiB.
- Organization: two 2 KiB banks.
- Data width: signed INT8.
- Supplies activation tiles to the matrix engine.
- The two banks are intended to support ping-pong operation.

### 4.2 Weight buffer

- Default total capacity: 4 KiB.
- Organization: two 2 KiB banks.
- Data width: signed INT8.
- Supplies weight tiles to the matrix engine.
- The two banks are intended to support ping-pong operation.

### 4.3 Double-buffering behavior

The architecture reserves two banks for activations and two banks for weights. The intended operating pattern is:

- One bank supplies the current computation.
- The other bank can be filled with data for a subsequent computation.
- Bank roles switch when the controller confirms that the relevant transfer and compute operations are complete.

The initial design must first establish correct single-tile operation. Actual load/compute overlap and bank-switching logic remain a later optimization milestone (planned for Day 46). Do not claim overlap until it is implemented and verified.

### 4.4 Accumulator buffer

- Default total capacity: 128 bytes.
- Organization: two 64-byte banks.
- Data width: signed INT32.
- Each 64-byte bank holds sixteen 32-bit values, equivalent to one 4×4 output tile.
- Supports preservation of partial sums across K tiles and transfer of completed results to post-processing.
- Ping-pong use is planned so one bank can hold or receive matrix results while the other is read for post-processing, subject to the controller schedule.

The precise read/write ports and arbitration must be defined during the memory RTL stage.

### 4.5 Parameter storage

A small register file stores per-layer or per-channel parameters needed by post-processing, including bias and fixed-point requantization parameters. The exact capacity and register map will be frozen when the quantization model is defined on Days 10–11.

---

## 5. Four-lane SIMD unit

### 5.1 Configuration

- Four parallel lanes.
- Initial data elements: signed INT8.
- Supports parallel element-wise operations.
- Receives completed matrix results or intermediate values from the relevant storage path.

### 5.2 Phase 1 operations

| Operation | Description | Scope |
|---|---|---|
| ReLU | Replace negative values with zero | Required |
| VADD | Add corresponding vector elements | Required |
| VSUB | Subtract corresponding vector elements | Basic extension, if schedule permits |
| VMUL | Multiply corresponding vector elements | Basic extension, if schedule permits |

Requantization is a separate fixed-point datapath/function in the post-processing pipeline; it may share arithmetic resources with the SIMD unit only if that sharing is explicitly designed and verified.

The first end-to-end MNIST inference path requires matrix multiplication, bias handling, requantization, and ReLU. VADD demonstrates an additional programmable vector operation.

### 5.3 Deferred SIMD features

The following are not Phase 1 requirements:

- Horizontal maximum (VMAX).
- Horizontal sum (VSUM).
- GELU/SiLU piecewise-linear lookup tables.
- A complete GPU-style SIMT execution model.

---

## 6. Quantization and post-processing

The matrix engine produces signed INT32 accumulated values. Before values are passed to the next INT8 layer, the post-processing path converts them to the required INT8 representation.

The intended sequence is:

1. Add bias in the accumulator domain.
2. Multiply by a fixed-point requantization multiplier (per-channel parameters may be used).
3. Apply the specified rounding rule.
4. Apply an arithmetic right shift.
5. Add the output zero-point, if the selected quantization scheme uses one.
6. Saturate to the signed INT8 range, −128 through +127.
7. Apply ReLU when enabled.

The high-level operation is:

\[
q = RoundShift(accumulator \times multiplier, shift) + zero\_point
\]

\[
output = Clamp(q, -128, 127)
\]

This is a high-level description. The exact multiplier representation, intermediate width, rounding convention, shift range, bias format, and order of operations must be defined in the Python golden model on Days 10–11 and then matched exactly in RTL.

Do not use floating-point arithmetic in the hardware requantization path unless the architecture is explicitly changed. The intended implementation is fixed-point integer arithmetic.

---

## 7. Controller and programming model

### 7.1 Phase 1 controller

Use an FSM-based controller and a simple internal register/command interface. The first version does not require a complete instruction-set architecture.

The controller must coordinate:

- Loading weights.
- Loading activations.
- Starting matrix computation.
- Draining/storing results.
- Running post-processing/SIMD operations.
- Reporting completion and errors/status.

A useful initial command set is:

| Command | Purpose |
|---|---|
| LOAD_WEIGHT | Load a weight tile or region |
| LOAD_ACT | Load an activation tile or region |
| GEMM | Execute a matrix tile operation |
| SIMD | Execute a supported vector operation |
| STORE | Store or expose completed results |
| DONE | Report completion |

These commands may initially be represented by control-register fields or a compact internal command encoding. The exact encoding is an implementation detail to be finalized during controller design.

### 7.2 Initial register interface

The initial control interface should expose the information needed to launch and monitor work, such as:

- CONTROL: start and operation selection.
- STATUS: busy, done, and error status.
- INPUT_ADDR: activation-buffer location.
- WEIGHT_ADDR: weight-buffer location.
- OUTPUT_ADDR: output/accumulator location.
- DIM_M, DIM_N, DIM_K: matrix dimensions.

This is an internal prototype interface, not yet a complete AXI implementation.

### 7.3 Deferred interface features

Defer the following until after the Phase 1 datapath is working:

- AXI4-Lite integration.
- AXI4 DMA master.
- Burst transfers.
- RISC-V or ARM SoC integration.
- 64-bit micro-ISA.
- Instruction FIFO and dependency scoreboard.
- Independent autonomous DMA, matrix, and SIMD engines.

---

## 8. Performance and activity counters

Add counters when the controller integration and verification environment are stable. The initial useful counters are:

- Total execution cycles.
- Systolic active cycles.
- Stall cycles.
- Completed MAC count.

A zero-gated MAC counter may be added with the zero-gating feature.

Counters must have clearly defined increment conditions and reset behavior. Use them to report measured execution behavior; do not infer array utilization or power savings from theoretical estimates alone.

---

## 9. Zero-value operand gating

Zero-value gating is a planned optimization, not a requirement for the first functional array.

The proposed condition is:

\[
skip\_multiply = (activation = 0) \lor (weight = 0)
\]

When either operand is zero, the design may suppress unnecessary multiplier/accumulator activity while preserving correct output behavior.

Implementation is planned for Day 47, after the baseline accelerator has been verified.

Any power or switching-activity benefit must be measured using a defined baseline and the same input workload. Do not claim a fixed percentage reduction in advance.

---

## 10. Verification strategy

The Python golden model is the functional reference for the hardware.

Verification should proceed incrementally:

1. MAC unit against Python reference vectors.
2. PE behavior and accumulator control.
3. 2×2 systolic array.
4. 4×4 array, including skew and output timing.
5. Buffers and tile movement.
6. Controller and top-level integration.
7. Bit-exact matrix results across random and directed tests.
8. Full MNIST layer and MLP inference comparison.

Required test categories include:

- Positive and negative operands.
- Zero operands.
- Maximum and minimum INT8 values.
- Accumulator boundary/overflow behavior.
- Reset and accumulator clear.
- Back-to-back operations.
- Matrix dimensions that require multiple tiles.
- K-dimension accumulation across multiple tiles.
- Buffer-bank switching once double buffering is implemented.
- Requantization rounding and saturation corner cases.

Use Icarus Verilog for simulation, cocotb for Python-driven verification, Verilator for linting, and Yosys for synthesis. The installed tool versions and Windows environment must be recorded in the project documentation.

---

## 11. FPGA and ASIC implementation targets

### 11.1 FPGA

- Initial target board: Digilent Nexys A7, subject to board availability and exact board variant.
- Initial planning clock: 50 MHz.
- Measure actual maximum clock frequency and timing slack.
- Record LUT, flip-flop, BRAM, and DSP usage.
- Do not assume multipliers map to DSP blocks; inspect synthesis and implementation reports.

### 11.2 ASIC experiment

- Target platform: SKY130.
- Tool flow: OpenLane/OpenROAD-compatible flow, depending on the environment that can be supported.
- Record synthesis cell counts, area, timing, utilization, and available power estimates.
- Clearly distinguish synthesis results from placed-and-routed physical results.
- FPGA and ASIC metrics are different and must not be presented as directly interchangeable.

The ASIC flow is a later milestone. The Windows-native RTL workflow remains the priority while a compatible physical-design environment is established.

---

## 12. Phase 1 exclusions and Phase 2 extensions

The following are deliberately excluded from the initial Phase 1 completion criteria:

- INT4 weight support (W4A8).
- Structured 2:4 sparsity.
- GELU/SiLU lookup-table implementation.
- VMAX and VSUM reductions.
- Full 64-bit micro-ISA.
- Instruction FIFO and hardware scoreboard.
- AXI4 DMA master and burst engine.
- RISC-V/ARM integration.
- ONNX compiler.
- Parameterizable 8×8 and 16×16 arrays.

These may be considered for Phase 2 only after the 4×4 INT8 design is functionally verified and its implementation results are documented.

---

## 13. Success criteria

Phase 1 is considered successful when:

1. The 4×4 INT8 systolic array computes correct results against the Python reference.
2. INT32 accumulation works across the required K tiling cases.
3. The activation, weight, and accumulator buffers operate correctly.
4. The controller can launch and complete supported operations.
5. The fixed-point post-processing path matches the Python golden model bit-for-bit.
6. The four-lane SIMD unit correctly executes its required operations.
7. The MNIST inference workload runs through the accelerator with documented accuracy.
8. The RTL passes the planned directed and randomized verification.
9. FPGA synthesis/implementation results are recorded, if the target board is available.
10. An ASIC-flow experiment is completed if the compatible environment is available; otherwise, the exact blocker and completed synthesis work are documented.

Performance claims must be supported by measured results and accompanied by the workload, clock frequency, cycle count, and measurement method.

---

## 14. Relationship to the 60-day roadmap

This specification defines the intended Phase 1 architecture. The existing 60-day roadmap remains the implementation schedule.

| Roadmap milestone | Specification work |
|---|---|
| Day 7 | Freeze this hardware specification |
| Day 8 | Architecture diagram and dataflow timing |
| Days 9–12 | MNIST model, quantization, golden model, test vectors |
| Days 13–20 | MAC, PE, systolic array, skew, array verification |
| Days 21–24 | Activation, weight, and accumulator buffers |
| Days 25–30 | Controller, post-processing, tiling, top-level integration |
| Days 31–36 | cocotb and full-system verification |
| Days 37–45 | Synthesis and physical implementation experiments |
| Day 46 | Implement and verify double-buffered load/compute overlap |
| Day 47 | Implement and measure zero-value operand gating |
| Days 48–60 | Re-verification, benchmarking, documentation, and presentation |

**Scope rule:** Do not expand the Phase 1 feature set before the 4×4 end-to-end design works. If time becomes constrained, defer optional SIMD operations and advanced optimizations before cutting verification.
