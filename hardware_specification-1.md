# INT8 Systolic-Array AI Accelerator: Hardware Specification v1.1

**Status:** frozen for implementation. Changes after this point need a dated entry in the *Changes* section with a reason.
**Supersedes:** v1.0 (Day 7). Merges selected ideas from the "Hybrid GPU-TPU Edge AI Accelerator" reference spec.

## 1. Goal
A parameterizable, TPU-style INT8 weight-stationary systolic-array accelerator for neural-network inference, with GPU-style tiling and double buffering. It is verified bit-exactly against a Python golden model, taken through RTL to GDSII on SKY130, and benchmarked against CPU and GPU baselines. Built-in performance counters make every reported number measurable.

## 2. Parameters

| Parameter | Value | Meaning |
|---|---|---|
| `N` | 4 | Array is N x N (scalable later) |
| `DATA_W` | 8 | Signed activation and weight width |
| `ACC_W` | 32 | Signed accumulator width |
| `MEM_W` | `N*DATA_W` = 32 | Memory word = one row of 4 INT8 |
| `ADDR_W` | 16 | Word address (256 KB external space) |
| `REQ_MODE` | 0 | 0 = per-layer shift, 1 = per-channel scale + shift (see 4.2) |
| `LANES` | `N` = 4 | Lane count of the fixed-function post-processing unit |
| Batch | `N` = 4 | Images per run |

## 3. Dataflow and tiling
- **Weight-stationary.** A 4x4 weight tile is held in the PEs. Four activation rows (one per image) stream in from the west with a diagonal skew. Partial sums flow south.
- **One pass** computes a 4x4 (batch x output-column) tile and adds it into the active accumulator bank.
- **K-loop:** repeat for all K/4 weight tiles of the same output columns, accumulating on chip, with no spills.
- **N-loop:** after the last K tile, the active bank swaps with the idle bank. The post-processing unit drains the finished bank while the array starts the next column tile on the other bank. The 4-lane post-processing unit takes one accumulator row (4 values) per cycle, so a tile drains in 4 cycles, hidden behind the next tile's K-loop.
- **Passes per batch of 4 images:** layer 1 (784 -> 64) = 196 x 16 = 3136; layer 2 (64 -> 10, padded to 12) = 16 x 3 = 48. Total 3184.
- **Padding:** zero-pad outputs from 10 to 12 so every tile is full.

## 4. Numeric specification

### 4.1 Arithmetic
- Inputs and weights: signed INT8, range [-128, 127].
- Products: signed 16-bit. Worst case (-128) x (-128) = 16384 = 2^14.
- Accumulation: signed INT32. Overflow needs more than 2^17 = 131072 worst-case accumulations, versus K = 784, so it is safe.

### 4.2 Post-processing (per output column c, in this order)

**REQ_MODE = 0 (baseline):**
```
t = acc + bias[c]                              (INT32)
r = (shift > 0) ? (t + (1 << (shift-1))) >>> shift : t
y = saturate_int8(r)
if relu_en: y = max(0, y)
```
`shift` is a per-layer 5-bit constant. `>>>` is an arithmetic shift.

**REQ_MODE = 1 (conditional, enabled only if Day 10 shows more than ~1% accuracy loss vs FP32):**
```
t = acc + bias[c]                              (INT32)
p = t * scale[c]                               (scale: unsigned 16-bit Q0.15; p needs 48-bit signed)
r = (shift[c] > 0) ? (p + (1 << (shift[c]-1))) >>> shift[c] : p
y = saturate_int8(r + zp_out)
if relu_en: y = max(0, y)
```
The Python golden model implements both modes and must match the RTL bit for bit, including the 48-bit intermediate.

### 4.3 Zero-value operand gating
When `gate_en = 1`, a PE holds its multiplier input registers (no toggling) in any cycle where the incoming activation or the stored weight is zero. The product is zero either way, so **results must be identical with gating on or off**. `gate_en` exists so the same test can be run both ways for a power comparison.

## 5. On-chip storage (tile-sized only)

| Buffer | Size | Notes |
|---|---|---|
| Weight tile buffer | 2 x 16 B | Double-buffered. Next tile loads during compute. |
| Activation tile buffer | 2 x 16 B | Double-buffered. |
| Bias tile buffer | 16 B | 4 x INT32 for the current column tile (REQ_MODE 1 adds scale/shift storage) |
| Output accumulators | 2 x 64 B = 128 B | Ping-pong banks, 4x4 x INT32 each |

All buffers expose an **SRAM-style synchronous port** (`en`, `we`, `addr`, `wdata`, `rdata` with registered read, 32-bit word), so they can later be swapped for an OpenRAM macro without touching the controller. The full model stays in the testbench's external memory. Activations are refetched per output-column tile, and the benchmark reports bytes moved so this trade-off is visible.

## 6. Interfaces
Clock `clk`; reset `rst` (synchronous, active-high).

**Host register port** (slave, 32-bit):

| Signal | Dir | Width |
|---|---|---|
| `reg_we` | in | 1 |
| `reg_addr` | in | 7 (byte offset) |
| `reg_wdata` | in | 32 |
| `reg_rdata` | out | 32 |

| Offset | Register | Contents |
|---|---|---|
| 0x00 | CTRL | bit0 `start`, bit1 `relu_en`, bit2 `pmu_clear` (self-clearing), bit3 `gate_en` |
| 0x04 | STATUS | bit0 `busy`, bit1 `done` |
| 0x08 | K | Input length in elements (multiple of 4) |
| 0x0C | NCOLS | Output columns (multiple of 4) |
| 0x10 | A_BASE | Activation base word address |
| 0x14 | B_BASE | Weight base word address |
| 0x18 | BIAS_BASE | Bias base word address |
| 0x1C | C_BASE | Output base word address |
| 0x20 | SHIFT | Requantization shift (5 bits) |
| 0x40 | PMU_CYCLES | Total busy cycles (read-only) |
| 0x44 | PMU_ACTIVE | Cycles with valid data in the array (read-only) |
| 0x48 | PMU_GATED | PE-cycles gated by the zero-value rule, valid data only (read-only) |
| 0x4C | PMU_STALL | Cycles stalled waiting on memory (read-only) |

**Memory master port** (to the testbench memory, 1-cycle read latency):

| Signal | Dir | Width |
|---|---|---|
| `mem_req` | out | 1 |
| `mem_we` | out | 1 |
| `mem_addr` | out | 16 |
| `mem_wdata` | out | 32 |
| `mem_rvalid` | in | 1 |
| `mem_rdata` | in | 32 |

## 7. Modules

| Module | Role |
|---|---|
| `pe` | Signed INT8 MAC with weight register, pass-through, and `gate_en` operand gating |
| `systolic_array` | N x N grid of PEs with input skew |
| `weight_buffer` | Double-buffered weight tile (SRAM-style port) |
| `act_buffer` | Double-buffered activation tile (SRAM-style port) |
| `acc_pingpong` | Two 4x4 INT32 accumulator banks with swap control |
| `postproc` | `LANES`-wide (4) fixed-function SIMD datapath: bias, rounding shift (optionally scale), saturate, ReLU; one accumulator row per cycle |
| `controller` | FSM sequencing the K and N loops and memory requests |
| `reg_if` | Host register block and PMU counters |
| `top` | Integration |

## 8. Verification plan
- Unit tests per module in cocotb against Python models.
- Full-system tests with random matrices and the MNIST layers.
- **Gating equivalence test:** identical outputs with `gate_en` on and off.
- **PMU consistency test:** counters match independent software counts for known inputs (for example all-zero activations must gate every valid PE-cycle).
- Verilator line and branch coverage reported, with a target above 90%.
- **Pass criteria:** hardware output bit-exact against the golden model, and MNIST accuracy identical to the quantized software model and within about 1% of FP32.

## 9. Non-goals (v1.1)
Floating point, caches, convolution layers, SIMT or warp-style threading, a programmable SIMD vector unit (the 4-lane post-processing is fixed-function), a micro-instruction set, non-linear LUTs, INT4 weight packing, structured sparsity, an AXI4 DMA master, and any off-chip interface beyond the simple memory port.

## 10. Phase 2 stretch list (in priority order, only after v1.1 is complete)
1. AXI4-Lite control slave wrapper around `reg_if`
2. `REQ_MODE = 1` per-channel requantization (earlier if Day 10 requires it)
3. SIMD vector add (VADD) for residual connections
4. INT4 weight unpacker (W4A8)
5. OpenRAM macro integration for the buffers
6. Micro-ISA with a decoupled command queue

## 11. Success metrics

| Metric | Target | Definition | Result |
|---|---|---|---|
| Clock frequency | 50 MHz (stretch 100) | Timing-clean post-route | TBD |
| Peak throughput | 1.6 GOP/s at 50 MHz | 16 MACs x 2 ops x f | TBD |
| Array utilization | above 80% on dense GEMM | `PMU_ACTIVE` / (`PMU_CYCLES` x 16) basis, measured in simulation | TBD |
| Memory traffic reduction | at least 3.5x vs untiled | Bytes moved by tiling vs 2 bytes per MAC untiled (theoretical limit at N=4 is 4x) | TBD |
| Gating power effect | report measured | Switching-activity reduction, `gate_en` on vs off | TBD |
| Accuracy vs FP32 | within ~1% | MNIST test set | TBD |
| Area (SKY130) | fits a small die | Post-route report | TBD |
| DRC / LVS | clean | Final GDSII | TBD |

## 12. Terminology and resume wording
- The systolic array is a **spatial dataflow** engine. It is neither SIMD nor SIMT.
- The post-processing unit is a **fixed-function 4-lane SIMD datapath**. It has no instructions.
- Accurate phrasing: "4-lane SIMD post-processing unit", "weight-stationary systolic array", "RTL-to-GDSII on SKY130".
- Do not claim: SIMT, a programmable vector unit, or "tapeout" (no chip is submitted for fabrication).

## Changes

| Date | Change | Reason |
|---|---|---|
| 2026-12-10 | Output accumulator became a 2 x 64 B ping-pong | Overlap post-processing with the next tile |
| 2026-12-10 | Added PMU counters and CTRL bits for `pmu_clear` and `gate_en` | Credible, measurable benchmarking |
| 2026-12-10 | `reg_addr` widened from 6 to 7 bits | PMU registers sit at offsets up to 0x4C |
| 2026-12-10 | Zero-value gating promoted into the base spec | Measurable power result |
| 2026-12-10 | Buffers use an SRAM-style synchronous port | Allows a later OpenRAM swap |
| 2026-12-10 | Added conditional `REQ_MODE = 1` (48-bit intermediate) | Safety net if power-of-2 requantization loses accuracy |
| 2026-12-10 | Deferred micro-ISA, SIMD/PWL-LUT, W4A8, sparsity, AXI4 DMA to Phase 2 | Scope versus the 60-day plan |
| 2026-12-10 | Post-processing fixed as a 4-lane (`LANES` = `N`) SIMD datapath draining one row per cycle | Parallel-lane design with negligible extra area; SIMT and programmable SIMD stay out of scope |
