# Accelerator Architecture

## 1. Overview

The design combines a 4×4 weight-stationary systolic array with a four-lane SIMD post-processing path. It executes matrix-vector work as a stream of K tiles, accumulates partial sums in INT32 storage, and applies bias and fixed-point requantization to produce INT8 outputs.

The architecture is inspired by GPU/TPU concepts; it is not a complete GPU or TPU.

## 2. Implemented datapath

1. Activation tile storage and read path.
2. Weight tile storage and read path.
3. Per-PE active/shadow weight registers.
4. 4×4 weight-stationary systolic array.
5. Two-bank INT32 accumulator storage.
6. Four-lane SIMD post-processing.
7. K-tile controller and streaming top-level integration.

The RTL simulation flow also includes testbenches for individual blocks, integrated tile execution, and MNIST inference.

## 3. Data formats

| Quantity | Representation |
|---|---|
| Activations | Signed INT8 |
| Weights | Signed INT8 |
| Multiplication product | Signed INT16 |
| Partial sums / accumulators | Signed INT32 |
| Post-processed output | Signed INT8 |

## 4. Systolic array

- Dimensions: 4 rows × 4 columns.
- Processing elements: 16.
- Dataflow: weight-stationary.
- Each PE performs signed INT8 multiply-accumulate operations into an INT32 partial sum.
- Activation values are skewed across rows to align operands.
- Weights are staged through shadow registers before being committed to active registers.
- The theoretical peak is 16 MAC operations per cycle when all 16 PEs are active and the array is fully utilized. This is an architectural peak, not a measured sustained throughput result.

## 5. Buffer organization

These are the implemented RTL storage capacities, not a target memory specification.

| Buffer | Organization | Total capacity |
|---|---|---:|
| Activation | 2 banks × 16 bytes | 32 bytes |
| Weight | 2 banks × 16 bytes | 32 bytes |
| Bias | 4 × INT32 | 16 bytes |
| Accumulator | 2 banks × 16 × INT32 | 128 bytes |

Each activation or weight bank stores one 4×4 tile of INT8 values. The full MNIST layer weights and activation vectors do not fit in these small buffers; the controller streams the computation as multiple K tiles.

The accumulator buffer stores two banks of sixteen INT32 values. The two banks support separate compute/drain ownership in the surrounding control flow.

Each PE also has an active and a shadow INT8 weight register. These registers are separate from the memory-side weight buffer.

## 6. Post-processing

The four-lane post-processing path:
- Adds one INT32 bias per lane.
- Applies a fixed-point multiplier and shift.
- Uses ties-away-from-zero rounding.
- Applies optional ReLU.
- Saturates the result to the supported signed INT8 output range.

The MNIST first layer uses ReLU and non-negative activation quantization. The output layer uses signed output values.

## 7. Streaming execution flow

1. A job is configured with accumulator bank/address and total K-tile count.
2. Each valid tile supplies activation and weight operands.
3. The first tile starts with a zero partial-sum seed.
4. Subsequent tiles read the previous partial sums from the accumulator buffer.
5. The systolic array computes the next tile contribution.
6. Updated partial sums are written back to the accumulator buffer.
7. After the final tile, the four-lane SIMD path applies bias and requantization.
8. The integrated interface reports completion, result validity, and error status.

The MNIST workload maps each output-channel group to a sequence of K tiles. It does not require the full layer to be resident on-chip.

## 8. Verification status

The project has simulation coverage for arithmetic blocks, the systolic array, buffers and controllers, K-tile accumulation, SIMD post-processing, and end-to-end MNIST inference. The automated subset validation reported 100 images verified with zero failures.

See [verification_results.md](verification_results.md) for the validation scope and limitations.

## 9. Not yet measured or completed

The current verification status does not establish FPGA operation. The following remain future work:
- Integrated top-level synthesis and inferred-resource review.
- Nexys A7 constraints and board-level integration.
- Place-and-route, timing closure, and bitstream generation.
- On-board inference validation.
- Measured frequency, resource utilization, power, and sustained throughput.

No FPGA timing, area, power, or speedup claims should be made until those measurements exist.
