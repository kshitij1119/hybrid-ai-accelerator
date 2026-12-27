# Hybrid GPU/TPU-Inspired Programmable AI Hardware Accelerator

> **Verilog HDL** · **Artix-7 (`xc7a100tcsg324-1`)** · **Vivado 2026.1 Post-Route @ 100 MHz (`WNS +0.647 ns`)** · **100/100 MNIST RTL Verified**

A synthesizable, bit-exact neural-network inference accelerator implemented in Verilog HDL. The architecture combines a **4×4 weight-stationary INT8 systolic array** (TPU-inspired) with a **4-lane pipelined SIMD fixed-point post-processing unit** (GPU-inspired), **dual-bank tile buffers**, an **AXI4-Lite / AXI4-Stream SoC wrapper**, and a **UART-to-AXI host bridge**.

The design is verified bit-exactly against a fixed-point Python MNIST reference model and has achieved **post-route timing closure at 100 MHz** on a Xilinx Artix-7 (`xc7a100tcsg324-1`, Nexys A7-100T) in Vivado 2026.1.

> **Scope note:** "GPU/TPU-inspired" describes the architectural concepts (systolic matrix compute + SIMD vector post-processing + double-buffered tiling); this is a focused educational/research inference accelerator, not a general-purpose GPU or commercial TPU.

---

## System Architecture

```mermaid
flowchart LR
    subgraph Host["UART Host Bridge (uart_accelerator_host)"]
        RX["uart_rx (115200 baud)"] --> PKT["uart_packet_rx (0xA5 sync + XOR)"]
        PKT --> DISP["uart_packet_dispatcher (0x01 / 0x02 / 0x10)"]
        DISP --> AXIL_M["uart_axi_lite_master"]
        DISP --> AXIS_M["uart_axi_stream_master"]
    end

    subgraph Top["AXI Accelerator Top (accelerator_axi_top)"]
        CTRL["accelerator_axi_lite_ctrl (CSR Map 0x00–0x40)"]
        BRIDGE["accelerator_axis_stream_bridge (5x32b Tile Unpack / 32b Out)"]
        subgraph Core["Streaming Compute Core (accelerator_streaming_simd_top)"]
            KTILE["k_tile_accumulator_controller"]
            SA["4x4 Weight-Stationary Systolic Array (16 PEs)"]
            ACC["Dual-Bank INT32 Accumulator Buffer"]
            SIMD["4-Lane Pipelined SIMD (Bias + Requant + ReLU)"]
            KTILE <--> SA
            SA <--> ACC
            ACC --> SIMD
        end
        CTRL --> Core
        CTRL --> BRIDGE
        BRIDGE --> Core
        Core --> BRIDGE
    end

    AXIL_M -- "AXI4-Lite" --> CTRL
    AXIS_M -- "AXI4-Stream (32-bit)" --> BRIDGE
    BRIDGE -- "AXI4-Stream Out (4xINT8)" --> OUT["Host / DMA Sink"]
```

### Core Compute & Storage Specifications

| Component | Implementation Detail |
|---|---|
| **Systolic Array** | 4×4 weight-stationary array (16 PEs), per-PE active & shadow INT8 weight registers, 16 MACs/cycle theoretical peak |
| **Numeric Pipeline** | Signed INT8 activations & weights → INT16 products → INT32 partial-sum accumulation → INT8 requantized output |
| **Activation / Weight Buffers** | 2 banks × 16 bytes each (32 bytes per operand buffer; tile-level streaming for arbitrarily large layers) |
| **Accumulator Buffer** | 2 banks × 16 × INT32 entries (128 bytes total) |
| **Bias Buffer** | 4 × INT32 registers (16 bytes) |
| **SIMD Post-Processing** | 4-lane pipelined bias add, fixed-point multiply-shift requantization, ties-away-from-zero rounding, saturation, optional ReLU |
| **SoC Interfaces** | AXI4-Lite control/status register slave (`0x00`–`0x40`) + 32-bit AXI4-Stream input/output data bridge |
| **Host Interface** | UART receiver (`CLKS_PER_BIT = 868` @ 100 MHz), framed packet parser (`0xA5` sync + XOR checksum), AXI-Lite & AXI-Stream masters |

---

## Project Progress & Verification Status

| Engineering Phase | Status | Evidence / Key Result |
|---|---|---|
| **1. Python Golden Reference & Quantization** | Completed | MNIST MLP (`784 → 64 → 10`): **97.40%** FP32, **97.37%** INT8 bit-exact software accuracy |
| **2. Core RTL Datapath & Controllers** | Completed | 4×4 systolic array, double-buffered tile storage, K-tile streaming controller, 4-lane pipelined SIMD |
| **3. End-to-End MNIST RTL Simulation** | Completed | **100 / 100** selected MNIST test images verified bit-exactly with **0 failures** |
| **4. AXI4-Lite & AXI4-Stream Integration** | Completed | Full register slave, stream tile bridge, error handling, and system-level RTL testbenches |
| **5. FPGA Synthesis & Post-Route Implementation** | Completed | Vivado 2026.1 on `xc7a100tcsg324-1` @ **100 MHz**: **WNS +0.647 ns**, **0 routing errors** |
| **6. UART-to-AXI Host Bridge** | Completed | Packet framing (`0x01`/`0x02`/`0x10`), dispatcher, AXI-Lite/Stream masters, and host RTL testbenches |
| **7. Board-Level FPGA Bring-Up (Nexys A7-100T)** | Next Milestone | Physical XDC pin/IO constraints, bitstream generation, and on-board UART hardware inference |

> **Accuracy vs. Verification Note:** The `100 / 100` RTL result confirms bit-exact functional equivalence against the Python fixed-point reference on 100 selected MNIST test images. It is a **hardware verification pass rate**, not a claim of 100% classification accuracy. Full 10,000-image RTL accuracy and on-board FPGA power/throughput measurements are planned for Phase 7.

---

## FPGA Post-Route Implementation Results (`accelerator_axi_top`)

Implemented standalone in **AMD Vivado v.2026.1** targeting the **Nexys A7-100T (`xc7a100tcsg324-1`)** at **100 MHz** (`10.000 ns` clock period).

### Timing Closure Progression (100 MHz Target)

| Stage | Design | WNS (ns) | TNS (ns) | WHS (ns) | Failing Endpoints | Status |
|---|---|---:|---:|---:|---:|---|
| Initial Core Synthesis (unpipelined SIMD) | `accelerator_streaming_simd_top` | `-16.225` | `-515.062` | `+0.137` | 32 / 3,668 | Setup Violation |
| Pipelined AXI Synthesis | `accelerator_axi_top` | `+2.594` | `0.000` | `+0.132` | 0 / 8,482 | **MET** |
| **Post-Route Implementation (Routed)** | **`accelerator_axi_top`** | **`+0.647`** | **`0.000`** | **`+0.026`** | **0 / 8,483** | **MET (0 route errors)** |

### Post-Route Resource Utilization (`xc7a100tcsg324-1`)

| Resource | Used | Available | Utilization | Notes |
|---|---:|---:|---:|---|
| **Slice LUTs** | 5,341 | 63,400 | 8.42% | 5,297 Logic + 44 Distributed RAM |
| **Slice Registers (FFs)** | 3,564 | 126,800 | 2.81% | 0 latches inferred |
| **Slices** | 1,614 | 15,850 | 10.18% | 1,095 SLICEL + 519 SLICEM |
| **DSP48E1** | 16 | 240 | 6.67% | Exact 1:1 mapping for 4×4 systolic array |
| **Block RAM Tiles** | 0 | 135 | 0.00% | Small tile buffers mapped to Distributed RAM / registers |
| **BUFGCTRL** | 1 | 32 | 3.13% | Single global clock domain (`clk`) |

*Note: Post-route timing was closed on internal clock-to-clock paths (`0` unconstrained internal endpoints, `8,591/8,591` routable nets fully routed). External I/O delay and physical pin constraints will be added in the board-level XDC wrapper.*

See [docs/fpga_implementation.md](docs/fpga_implementation.md) for full synthesis, routing, and critical-path analysis.

---

## Repository Structure

```text
hybrid-ai-accelerator/
├── hardware/
│   ├── rtl/                  # Synthesizable Verilog RTL (core, buffers, SIMD, AXI4, UART host)
│   ├── tb/                   # Unit, integration, MNIST, AXI4, and UART host testbenches
│   └── test_vectors/         # Bit-exact reference vectors for MAC, array, requant, and MNIST
├── software/
│   └── mnist/                # PyTorch training, INT8 quantization, bit-exact reference & hex exporters
├── scripts/
│   ├── run_regression.ps1          # Automated Icarus Verilog regression suite (Core + AXI + UART)
│   ├── run_mnist_validation.ps1    # Automated 100-image end-to-end MNIST RTL validation
│   ├── run_axi_synthesis.tcl       # Vivado synthesis script for accelerator_axi_top
│   └── run_axi_implementation.tcl  # Vivado opt/place/phys_opt/route implementation script
└── docs/
    ├── architecture.md             # Full system & datapath architecture
    ├── axi_and_uart_interface.md   # AXI4-Lite CSR map, AXI4-Stream framing & UART packet protocol
    ├── fpga_implementation.md      # Vivado 2026.1 synthesis & post-route timing/utilization report
    ├── verification_results.md     # Simulation coverage, MNIST validation & testbench summary
    ├── hardware_specification.md   # Phase 1 baseline hardware specification
    ├── test_vectors.md             # Test vector format and generation workflow
    └── milestones/                 # Daily engineering verification logs (Days 9–20)
```

---

## Quickstart & Reproduction

### 1. Run RTL Regression Suite (Windows / OSS CAD Suite)
```powershell
. "C:\oss-cad-suite\oss-cad-suite\environment.ps1"
powershell -ExecutionPolicy Bypass -File scripts\run_regression.ps1
```

### 2. Run 100-Image End-to-End MNIST RTL Validation
```powershell
. "C:\oss-cad-suite\oss-cad-suite\environment.ps1"
powershell -ExecutionPolicy Bypass -File scripts\run_mnist_validation.ps1
```
Logs and the per-image CSV summary are written locally to `logs\mnist_100\` (excluded from Git).

### 3. Reproduce Vivado Synthesis & Post-Route Implementation
```powershell
vivado -mode batch -source scripts\run_axi_synthesis.tcl
vivado -mode batch -source scripts\run_axi_implementation.tcl
```
Reports and checkpoints are generated under `build\synthesis\axi\` and `build\implementation\axi\`.

---

## Documentation Index

- **[Architecture Overview](docs/architecture.md)** — Systolic array, buffer hierarchy, K-tile streaming, pipelined SIMD, AXI wrapper, and UART host.
- **[AXI4 & UART Interface Specification](docs/axi_and_uart_interface.md)** — Register map (`0x00`–`0x40`), AXI4-Stream tile framing, and UART binary packet protocol.
- **[FPGA Synthesis & Implementation Report](docs/fpga_implementation.md)** — Vivado 2026.1 timing closure progression, resource utilization, and routing metrics.
- **[Verification Results](docs/verification_results.md)** — Full testbench matrix across compute core, MNIST inference, AXI4 interfaces, and UART host.
- **[Hardware Specification (Phase 1 Baseline)](docs/hardware_specification.md)** — Original architectural specification and numeric contracts.
- **[Test Vectors Guide](docs/test_vectors.md)** — Reference vector generation and validation flow.
- **[Milestone Logs](docs/milestones/)** — Historical day-by-day engineering logs (Days 9–20).
