# FPGA Synthesis & Physical Implementation Report

This report documents the **Vivado v.2026.1** synthesis and full place-and-route implementation results for the integrated AXI4 accelerator (`accelerator_axi_top`) targeting the **Digilent Nexys A7-100T** (`xc7a100tcsg324-1`).

---

## 1. Tool & Target Configuration

| Parameter | Value |
|---|---|
| **EDA Tool** | AMD Vivado v.2026.1 (win64, Build 6511674) |
| **Top Module** | `accelerator_axi_top` |
| **Target Device** | `xc7a100tcsg324-1` (Artix-7, Speed Grade `-1`) |
| **Target Clock** | `100.000 MHz` (`10.000 ns` period, 50% duty cycle) |
| **Synthesis Flow** | `scripts/run_axi_synthesis.tcl` (`-flatten_hierarchy full`) |
| **Implementation Flow** | `scripts/run_axi_implementation.tcl` (`opt_design` → `place_design` → `phys_opt_design` → `route_design`) |

---

## 2. Timing Closure Progression (100 MHz)

Initial synthesis of the unpipelined compute core exhibited a `-16.225 ns` setup violation in the combinational SIMD requantization path. Pipelining `simd_postprocess.v` and integrating the AXI4 control/stream wrapper closed timing cleanly through full routing.

| Design Stage | Top Module | WNS (ns) | TNS (ns) | WHS (ns) | THS (ns) | WPWS (ns) | Failing Endpoints |
|---|---|---:|---:|---:|---:|---:|---:|
| Initial Core Synthesis (`xc7a100t`) | `accelerator_streaming_simd_top` | `-16.225` | `-515.062` | `+0.137` | `0.000` | `+3.750` | 32 / 3,668 |
| Initial Core Synthesis (`xc7a50t`) | `accelerator_streaming_simd_top` | `-16.852` | `-534.277` | `+0.142` | `0.000` | `+3.750` | 32 / 3,668 |
| Pipelined AXI Synthesis (`xc7a100t`) | `accelerator_axi_top` | `+2.594` | `0.000` | `+0.132` | `0.000` | `+3.750` | 0 / 8,482 |
| **Post-Route Implementation (`xc7a100t`)** | **`accelerator_axi_top`** | **`+0.647`** | **`0.000`** | **`+0.026`** | **`0.000`** | **`+3.750`** | **0 / 8,483** |

### Post-Route Critical Path Summary
- **Slack (MET):** `+0.647 ns` (Slow Process Corner, 10.000 ns requirement)
- **Source:** `control_unit/awaddr_reg_reg[7]/C`
- **Destination:** `control_unit/multiplier_config_reg[90]/CE`
- **Data Path Delay:** `8.982 ns` — Logic: `2.703 ns` (`30.1%`), Route: `6.279 ns` (`69.9%`)
- **Logic Levels:** 10 (`CARRY4=4`, `LUT2=1`, `LUT4=3`, `LUT6=2`)

---

## 3. Post-Route Resource Utilization (`xc7a100tcsg324-1`)

| Resource Category | Used | Available | Utilization |
|---|---:|---:|---:|
| **Slice LUTs** | 5,341 | 63,400 | 8.42% |
| — LUT as Logic | 5,297 | 63,400 | 8.35% |
| — LUT as Distributed RAM | 44 | 19,000 | 0.23% |
| **Slice Registers (Flip-Flops)** | 3,564 | 126,800 | 2.81% |
| — Latches | 0 | 126,800 | 0.00% |
| **Slices** | 1,614 | 15,850 | 10.18% |
| **DSP48E1** | 16 | 240 | 6.67% |
| **Block RAM Tiles** | 0 | 135 | 0.00% |
| **F7 Muxes** | 6 | 31,700 | 0.02% |
| **BUFGCTRL** | 1 | 32 | 3.13% |
| **Unique Control Sets** | 81 | 15,850 | 0.51% |

### Primitive Highlights
- `DSP48E1`: **16** — clean 1:1 mapping for the 4×4 systolic array MACs.
- `FDRE` / `FDSE`: **3,563** / **1** — synchronous reset/enable flip-flops, zero unintended latches.
- `RAMD32` / `RAMS32`: **68** / **20** — distributed memory inferred for the compact dual-bank tile buffers.

---

## 4. Routing & Timing Sanity Checks

- **Logical Nets:** 14,317
- **Routable Nets:** 8,591 — **8,591 / 8,591 fully routed**
- **Routing Errors:** **0**
- **Combinational Loops:** **0**
- **Latch Loops:** **0**
- **Unconstrained Internal Endpoints:** **0**

---

## 5. Engineering Scope & Next Steps

This implementation run validates `accelerator_axi_top` as a standalone routed design on `xc7a100tcsg324-1`:
- External I/O ports currently have no board-level `set_input_delay` / `set_output_delay` constraints (93 input ports, 76 output ports) because `accelerator_axi_top` is an internal SoC IP block intended to connect to `uart_accelerator_host` (or an AXI interconnect) inside a board-level top wrapper.
- **Next Steps:** Wrap `uart_accelerator_host` + `accelerator_axi_top` + UART TX response encoder with a Nexys A7-100T `.xdc` constraint file, generate the bitstream, and measure real on-board inference latency and power.
