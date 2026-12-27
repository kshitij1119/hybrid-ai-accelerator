# AXI4 & UART Host Interface Specification

This document specifies the memory-mapped control plane (**AXI4-Lite**), streaming data plane (**AXI4-Stream**), and serial host protocol (**UART**) implemented in `hardware/rtl/`.

---

## 1. AXI4-Lite Control & Status Register Map (`accelerator_axi_lite_ctrl.v`)

- **Address Width:** 8-bit (`0x00`–`0xFF`)
- **Data Width:** 32-bit, byte-write strobes (`s_axi_wstrb`) supported
- **Error Response:** Writes to read-only (`0x04`) or unmapped addresses return `SLVERR` (`2'b10`); valid transactions return `OKAY` (`2'b00`).

| Offset | Register | Access | Bitfields / Description |
|---|---|---|---|
| `0x00` | `CONTROL` | W (reads `0`) | `[0]` `start_pulse` — self-clearing 1-cycle start pulse when written `1` |
| `0x04` | `STATUS` | R (write → `SLVERR`) | `[0]` `busy`, `[1]` `done`, `[2]` `error`, `[3]` `result_valid`, `[31:4]` reserved (`0`) |
| `0x08` | `ACC_BANK` | R/W | `[0]` active accumulator bank select (`0` or `1`) |
| `0x0C` | `ACC_BASE` | R/W | `[3:0]` base address in accumulator buffer |
| `0x10` | `K_TILES` | R/W | `[7:0]` total number of K-tiles for the current job (`1..255`) |
| `0x20` | `BIAS0` | R/W | `[31:0]` Lane 0 signed INT32 bias |
| `0x24` | `BIAS1` | R/W | `[31:0]` Lane 1 signed INT32 bias |
| `0x28` | `BIAS2` | R/W | `[31:0]` Lane 2 signed INT32 bias |
| `0x2C` | `BIAS3` | R/W | `[31:0]` Lane 3 signed INT32 bias |
| `0x30` | `MULT0` | R/W | `[31:0]` Lane 0 fixed-point requantization multiplier |
| `0x34` | `MULT1` | R/W | `[31:0]` Lane 1 fixed-point requantization multiplier |
| `0x38` | `MULT2` | R/W | `[31:0]` Lane 2 fixed-point requantization multiplier |
| `0x3C` | `MULT3` | R/W | `[31:0]` Lane 3 fixed-point requantization multiplier |
| `0x40` | `QUANT_CONFIG` | R/W | `[7:0]` shift bits `[7:0]`, `[15:8]` shift bits `[15:8]`, `[23:16]` shift bits `[23:16]`, `[27:24]` per-lane ReLU enable `[3:0]` |

---

## 2. AXI4-Stream Data Plane (`accelerator_axis_stream_bridge.v`)

### Input Stream (`s_axis_*`, 32-bit)
Each K-tile consists of **5 consecutive 32-bit words** (20 bytes total):

| Beat (`word_index`) | Contents | Width |
|---|---|---|
| Word 0 | 4 × INT8 activations (`tile_activation[31:0]`) | 32 bits |
| Word 1 | 4 × INT8 weights (`tile_weights[31:0]`) | 32 bits |
| Word 2 | 4 × INT8 weights (`tile_weights[63:32]`) | 32 bits |
| Word 3 | 4 × INT8 weights (`tile_weights[95:64]`) | 32 bits |
| Word 4 | 4 × INT8 weights (`tile_weights[127:96]`) | 32 bits |

- `s_axis_tlast` must be asserted on the final word (Word 4) of the final K-tile (`tile_index == k_tiles_total - 1`).
- Early or missing `tlast` asserts `stream_error` and halts stream ingestion safely.
- Backpressure is cleanly propagated via `s_axis_tready` while waiting for `tile_ready` from the compute core.

### Output Stream (`m_axis_*`, 32-bit)
- Emits **1 packed 32-bit word** containing the 4 post-processed INT8 output lanes (`m_axis_tdata[31:0]`).
- `m_axis_tkeep = 4'b1111`, `m_axis_tlast = 1'b1`.
- If a new core result arrives while an unconsumed output word is stalled by `m_axis_tready == 0`, `output_error` is asserted.

---

## 3. UART Host Binary Packet Protocol (`uart_accelerator_host.v`)

- **Physical Layer:** 8N1 UART (`uart_rx.v`, `uart_tx.v`), parameterized by `CLKS_PER_BIT` (default `868` for **115,200 baud @ 100 MHz**).
- **Packet Frame Format (`uart_packet_rx.v`):**

```text
+------------+----------+--------+--------------------------+----------+
| SYNC (1 B) | CMD (1 B)| LEN(1B)| PAYLOAD (LEN bytes)      | CHK (1 B)|
|   0xA5     |          |        | (max 20 bytes)           |   XOR    |
+------------+----------+--------+--------------------------+----------+
```

- **Checksum:** Byte-wise XOR of `CMD`, `LEN`, and every `PAYLOAD` byte. Packets failing length validation or checksum verification assert `packet_error` and are discarded.

### Supported Commands (`uart_packet_dispatcher.v`)

| Command | Name | Payload Length | Payload Layout | Target Master |
|---|---|---:|---|---|
| `0x01` | `CMD_AXI_WRITE` | 5 bytes | `[0]` 8-bit AXI address, `[1..4]` 32-bit write data | `uart_axi_lite_master.v` |
| `0x02` | `CMD_AXI_READ` | 1 byte | `[0]` 8-bit AXI address | `uart_axi_lite_master.v` |
| `0x10` | `CMD_TILE` | 20 bytes | 4-byte activation word + 16-byte weight tile (emitted as 5×32-bit AXI-Stream beats) | `uart_axi_stream_master.v` |

Any other command opcode asserts `unsupported_command`.
