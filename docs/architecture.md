# Accelerator Architecture

## 1. Overview

The accelerator combines a **4×4 weight-stationary INT8 systolic array** with a **4-lane pipelined SIMD post-processing unit**, wrapped in industry-standard **AXI4-Lite** (control/status) and **AXI4-Stream** (data streaming) interfaces, and driven by a **UART-to-AXI host bridge** for standalone FPGA bring-up.

Matrix-vector and tiled matrix-matrix workloads execute as a stream of K-tiles: partial sums accumulate on-chip in dual-bank INT32 storage, and upon completion of the final K-tile, the 4-lane SIMD pipeline applies bias addition, fixed-point requantization, rounding, saturation, and optional ReLU to emit packed INT8 outputs.

The design is inspired by GPU/TPU architectural principles; it is a focused inference accelerator rather than a general-purpose GPU or commercial TPU.

---

## 2. System Hierarchy

| Layer | Top Module | Key Submodules |
|---|---|---|
| **Host Interface** | `uart_accelerator_host.v` | `uart_rx.v`, `uart_tx.v`, `uart_packet_rx.v`, `uart_packet_dispatcher.v`, `uart_axi_lite_master.v`, `uart_axi_stream_master.v` |
| **AXI4 SoC Wrapper** | `accelerator_axi_top.v` | `accelerator_axi_lite_ctrl.v`, `accelerator_axis_stream_bridge.v` |
| **Streaming Core** | `accelerator_streaming_simd_top.v` | `k_tile_accumulator_controller.v`, `systolic_array_accum.v`, `accumulator_buffer.v`, `simd_postprocess.v` |
| **Compute & Memory Primitives** | `systolic_array_accum.v` / `accelerator_top.v` | `systolic_pe.v`, `mac_pe.v`, `activation_buffer.v`, `weight_buffer.v`, `accumulator_buffer.v` + bank controllers |

---

## 3. Data Formats

| Quantity | Representation | Range / Width |
|---|---|---|
| Activations | Signed INT8 | `[-128, 127]` (8-bit) |
| Weights | Signed INT8 | `[-128, 127]` (8-bit) |
| Multiplication product | Signed INT16 | 16-bit per PE |
| Partial sums / accumulators | Signed INT32 | 32-bit per lane |
| Bias & requantization multiplier | Signed / Fixed-point INT32 | 32-bit per lane |
| Post-processed output | Signed INT8 | Packed 4×INT8 (32-bit word) |

---

## 4. 4×4 Weight-Stationary Systolic Array

- **Dimensions:** 4 rows × 4 columns (16 processing elements).
- **Dataflow:** Weight-stationary with diagonal activation skew and southward partial-sum propagation.
- **Shadow Weight Staging:** Each PE contains both an active and a shadow INT8 weight register so the next tile's weights can be preloaded without stalling active computation.
- **DSP Mapping:** Synthesizes 1:1 onto **16 DSP48E1** slices on Xilinx Artix-7 (`xc7a100tcsg324-1`).
- **Theoretical Peak:** 16 MACs/cycle at 100% array utilization (architectural peak; sustained throughput depends on K-tile streaming and host bandwidth).

---

## 5. On-Chip Tile Buffer Organization

These are the implemented RTL tile storage capacities (not full-layer memories; larger layers stream as K-tiles):

| Buffer | Organization | Total Capacity | FPGA Mapping |
|---|---|---:|---|
| **Activation Buffer** | 2 banks × 16 bytes | 32 bytes | Distributed RAM / Registers |
| **Weight Buffer** | 2 banks × 16 bytes | 32 bytes | Distributed RAM / Registers |
| **Bias Registers** | 4 × INT32 | 16 bytes | Flip-Flops |
| **Accumulator Buffer** | 2 banks × 16 × INT32 | 128 bytes | Distributed RAM / Registers |

Dual-bank organization separates active compute ownership from preload/drain phases. Because tile buffers are compact, Vivado maps them to **44 LUTs as Distributed RAM** and registers with **0 Block RAM tiles** consumed.

---

## 6. Four-Lane Pipelined SIMD Post-Processing

The post-processing unit (`simd_postprocess.v`) operates across 4 parallel lanes per output vector:
1. Adds a per-lane INT32 bias (`bias_config`).
2. Multiplies by a per-lane fixed-point multiplier (`multiplier_config`) and right-shifts (`shift_config`).
3. Applies **ties-away-from-zero** rounding.
4. Applies optional per-lane **ReLU** (`relu_config`).
5. Saturates each lane to signed INT8 and packs all 4 lanes into a 32-bit output word.

Pipelining the SIMD post-processing datapath eliminated the initial `-16.225 ns` setup violation and enabled clean **100 MHz post-route timing closure (`+0.647 ns` WNS)**.

---

## 7. Streaming Execution Flow

1. **Configuration (AXI4-Lite):** Host writes `ACC_BANK`, `ACC_BASE`, `K_TILES`, `BIAS0–3`, `MULT0–3`, and `QUANT_CONFIG` registers, then pulses `CONTROL[0]` (`start`).
2. **Tile Ingestion (AXI4-Stream):** `accelerator_axis_stream_bridge` collects 5×32-bit beats per tile (1 activation word + 4 weight words) and issues `(tile_weights, tile_activation)` handshakes to the core.
3. **K-Tile Accumulation:** For tile 0, the systolic array seeds partial sums with zero; for tiles `1 .. K-1`, `k_tile_accumulator_controller` reads prior INT32 partial sums from `accumulator_buffer`, accumulates the new contribution, and writes updated sums back.
4. **Post-Processing & Output:** After the final K-tile, the 4-lane SIMD unit produces the packed 32-bit (4×INT8) output word, which the stream bridge emits over `m_axis_tdata` with `m_axis_tvalid`, `m_axis_tlast`, and `m_axis_tkeep = 4'b1111`.
5. **Status & Error Reporting:** `STATUS` (`0x04`) exposes `busy`, `done`, `error`, and `result_valid`. Protocol/stream framing violations assert `stream_error` or `output_error`.

---

## 8. UART Host Integration

To allow direct PC-to-FPGA inference testing without requiring a soft CPU (e.g., MicroBlaze), `uart_accelerator_host.v` bridges serial UART bytes into AXI4-Lite register transactions and AXI4-Stream tile transfers. See [axi_and_uart_interface.md](axi_and_uart_interface.md) for the full register map and packet protocol.

---

## 9. Next Engineering Phase

The compute core, AXI4 SoC wrapper, and UART host bridge are complete in RTL, and `accelerator_axi_top` is post-route timing closed at 100 MHz on `xc7a100tcsg324-1`. Remaining work is physical board bring-up on the Nexys A7-100T:
- Top-level board wrapper connecting `uart_accelerator_host` + `accelerator_axi_top` + UART TX response path.
- Nexys A7-100T `.xdc` pin, clock, and I/O timing constraints.
- Bitstream generation and live on-board MNIST inference validation with measured hardware throughput and power.
