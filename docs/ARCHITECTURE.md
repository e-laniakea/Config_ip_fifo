# Config_ip_fifo Architecture & Legacy Audit

[English](ARCHITECTURE.md) | [中文架构说明](ARCHITECTURE_CN.md)

## 1. Legacy Codebase Audit

Before designing `Config_ip_fifo`, four legacy FIFO variants were audited against Cummings' async FIFO & CDC guidelines [1][2]:

| Legacy Variant | Architecture Style | Critical Defects & Missing Features Found | Resolution in `Config_ip_fifo` |
|---|---|---|---|
| `asyn_fifo/` (Mar 2025) | Cummings Style #1 (Gray-only counter) | 1. **`fifomem` missing `wfull` write guard**: `wclken` tied directly to `winc`, allowing writes to corrupt unread data when full (SNUG 2002 Rev 1.2 Sec. 12.2 bug).<br>2. **Incomplete sensitivity list in `wptr_full.v`**: `always @(wptr or winc)` omits `wfull` (the exact Mario da Costa errata fixed in Rev 1.2).<br>3. **Unpropagated top-level parameters**: `fifo.v` omits `#(DSIZE, ASIZE)` when instantiating submodules.<br>4. **Long Gray → Bin → +1 → Gray critical path**. | Upgraded to Cummings Style #2 dual binary+Gray pointers (`fifo_wptr_ctrl.v`, `fifo_rptr_ctrl.v`), gated `wr_accept = wr_en & ~full_reg & ~wr_rst_busy`, and unified top-level parameterization. |
| `asyn_fifo_20260730/` | Cummings Style #2 (Symmetric) | Fixed `wfull` guard and parameter passing, but lacks `ASYNC_REG` placement attributes, reset synchronizers, Block RAM inference (uses combinational `assign rdata = mem[raddr]`), `data_count`, programmable/almost flags, overflow/underflow indicators, and FWFT/Standard mode selection. | Added `fifo_cdc_sync.v` with `ASYNC_REG`/`SHREG_EXTRACT`, `fifo_rst_sync.v` with `rst_busy`, synchronous `fifo_mem.v`, full flag suite, and selectable `FWFT_MODE`. |
| `asyn_fifo_20260802/` | Asymmetric Style #2 (`32 → 256`) | 1. **No Block RAM inference**: combinational read (`assign group_rdata[...] = MEM[raddr]`) prevents `RAMB18E1`/`RAMB36E1` inference, forcing a 64 Kbit (`2048×32`) buffer into Distributed LUT-RAM/FFs.<br>2. **1-cycle data-count skew**: `fifo_data_count.v` computes counts from current `wbin`/`rbin` while `wfull`/`rempty` register from `wbinnext`/`rbinnext`, causing `wr_data_count`/`rd_data_count` to lag status flags by 1 cycle; also uses `* WRITE_RATIO` instead of bit shifts.<br>3. **Missing `ASYNC_REG` & `SHREG_EXTRACT = "NO"`**: Vivado can scatter synchronizer FFs or pack them into SRL shift registers, degrading MTBF.<br>4. **No reset synchronization or `rst_busy` gating** ([2] Sec. 5.5).<br>5. **Hardcoded async-read FWFT only**: `rd_data_vld = ~rempty_next`, no Standard mode, and combinational read exposes empty-slot write glitches to `rclk`.<br>6. **Missing production flags**: no `almost_full/empty`, `prog_full/empty`, `wr_ack`, `overflow/underflow`, `SYNC_STAGES`, sync mode, or AXI4-Stream wrapper. | Rebuilt `fifo_mem.v` with registered `rclk` reads (true `RAMB18E1`/`RAMB36E1` inference + `LUTRAM` option), computed `wr_data_count`/`rd_data_count` from `wbinnext`/`rbinnext` via exact bit-shifts, added `fifo_fwft_adapter.v` for zero-bubble BRAM FWFT, added reset synchronizers, full flags, and `config_fifo_axis.v`. |
| `sync_fifo/sync_fifo.v` (Sep 2026) | Single-clock synchronous | 1. **Incompatible port interface** compared to async FIFO.<br>2. **Blocks BRAM inference**: RAM write block checks `if (!i_rst && write_accept)` inside the memory array process and applies an async reset to `o_data`, preventing Vivado from absorbing output registers into `RAMB18E1`/`RAMB36E1`. | Unified into `config_fifo.v` via `FIFO_ASYNC = 0`, sharing identical ports, flags, BRAM/LUTRAM memory, and FWFT/Standard behavior with zero CDC overhead. |

---

## 2. `Config_ip_fifo` Hardware Architecture

```text
                       Write Clock Domain (wclk)                 |                 Read Clock Domain (rclk)
                                                                 |
  wrst_n ──┬──► [fifo_rst_sync] ──► wrst_n_int, wr_rst_busy      |  rrst_n ──┬──► [fifo_rst_sync] ──► rrst_n_int, rd_rst_busy
           └───────────── (combined async assert) ───────────────┼───────────┘
                                                                 |
  wr_en ──► [fifo_wptr_ctrl] ──► wptr (Gray) ────────────────────┼──► [fifo_cdc_sync (ASYNC_REG)] ──► rq2_wptr
  din   ──┐  • Style #2 bin+Gray   • full / almost_full          |                                        │
          │  • wr_data_count       • prog_full / wr_ack / ovf    |                                        ▼
          │  • wr_accept, waddr, wsub                            |     wq2_rptr ◄── [fifo_cdc_sync] ◄── [fifo_rptr_ctrl]
          ▼                                                      |                                        │  • Style #2 bin+Gray
   ┌─────────────────────────────────────────────────────────────┼────────────────────────────────────┐   │  • core_empty / rd_data_count
   │             fifo_mem (Synchronous Simple Dual-Port RAM)     │  Registered posedge rclk read      │◄──┘  • raddr, rsub, core_rd_accept
   │  BANK_COUNT ∈ {1,2,4,8} | BRAM (RAMB18/36) or LUT-RAM       │  MSB-first or LSB-first packing    │
   └─────────────────────────────────────────────────────────────┼────────────────────────────────────┘
                                                                 |                  │ mem_rdata (1-cycle sync read)
                                                                 |                  ▼
                                                                 |        ┌───────────────────────┐
                                                                 |        │ FWFT_MODE == 1 ?      │
                                                                 |        │  Yes: fifo_fwft_      │──► dout, valid, empty,
                                                                 |        │       adapter (2-deep │    almost_empty, prog_empty,
                                                                 |        │       skid prefetch)  │    rd_data_count, underflow
                                                                 |        │  No : direct bypass   │
                                                                 |        └───────────────────────┘
```

### 2.1 Gray Style #2 Dual-Pointer Controllers (`fifo_wptr_ctrl.v`, `fifo_rptr_ctrl.v`)
- **Dual Binary + Gray Counters**: Each domain increments a binary group counter (`wbinnext = wbin + write_group_done`) and converts to Gray code (`wgraynext = (wbinnext >> 1) ^ wbinnext`) in parallel, keeping RAM addressing (`waddr = wbin[ADDR_WIDTH-1:0]`) free of Gray-to-binary decode delay.
- **Exact Asynchronous Full & Empty Equations**:
  - `rempty_next = (rgraynext == rq2_wptr)`
  - `wfull_next = (wgraynext == {~wq2_rptr[ADDR_WIDTH:ADDR_WIDTH-1], wq2_rptr[ADDR_WIDTH-2:0]})`
- **Zero-Skew Occupancy Counters**: Both `wr_data_count` and `rd_data_count` are registered from `wbinnext`/`wsub_next` and `rbinnext`/`rsub_next` on the exact same clock edge as `full`/`empty`, eliminating the 1-cycle flag-to-count skew present in `asyn_fifo_20260802/`.
- **Single-Clock Mode (`FIFO_ASYNC = 0`)**: The `generate` blocks bypass both `fifo_cdc_sync` instances and compare `wbinnext` vs `rbinnext` directly in the single `wclk` domain, achieving 0-cycle synchronization overhead and zero wasted synchronizer flip-flops.

### 2.2 Metastability-Hardened CDC Synchronizer (`fifo_cdc_sync.v`)
- Parameterized `STAGES` (`SYNC_STAGES ≥ 2`, defaulting to 2, configurable to 3+ for high-frequency domains).
- Decorated with `(* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *)` so Vivado places all synchronizer stages in the same slice with minimal routing delay and never collapses them into `SRL16E`/`SRL32E` shift registers.

### 2.3 Async-Assert / Sync-Deassert Reset Bridge (`fifo_rst_sync.v`)
- Implements the async-assert / sync-deassert reset synchronizer [2] (Sec. 5.5).
- With `FIFO_ASYNC=1, RESET_SYNC_EN=1`, either reset flushes both domains; release is synchronized locally. With `RESET_SYNC_EN=0`, external reset bridges must provide this coordinated flush and local synchronous release; independent one-sided resets are unsupported.
- `wr_rst_busy` and `rd_rst_busy` mask `wr_accept`, `rd_accept`, and `valid`, and force `full = 1` / `empty = 1` during reset release so neither side can access half-reset pointers.

### 2.4 Synchronous Asymmetric Memory (`fifo_mem.v`)
- Supports symmetric (`1:1`) and asymmetric (`1:2`, `2:1`, `1:4`, `4:1`, `1:8`, `8:1`) port ratios via `BANK_COUNT = GROUP_WIDTH / LANE_WIDTH` independent lane memories.
- **True Block RAM Inference**: Write port (`always @(posedge wclk)`) and read port (`always @(posedge rclk)`) have no reset on the memory array or output register (`rdata_q`), allowing Vivado to cleanly map `MEM_TYPE = "BRAM"` (or `"AUTO"` when `TOTAL_BITS ≥ BRAM_THRESHOLD_BITS`) directly to `RAMB18E1` / `RAMB36E1` primitives, and `"LUTRAM"` to Distributed RAM (`RAM64M`/`RAM32M`) + slice FFs.
- **Configurable Lane Ordering**: `FIRST_WORD_MSB = 1` matches Xilinx FIFO Generator PG057 and `asyn_fifo_20260802`; `FIRST_WORD_MSB = 0` provides LSB-first packing. For wide-to-narrow reads (`READ_RATIO > 1`), `rsub_q` is registered on `posedge rclk` alongside `rdata_q` so lane muxing aligns exactly with synchronous memory output data.

### 2.5 Zero-Bubble 2-Entry FWFT Adapter (`fifo_fwft_adapter.v`)
- Converts the 1-cycle synchronous BRAM/LUT-RAM read path into 0-cycle First-Word-Fall-Through (`FWFT_MODE = 1`) without sacrificing BRAM inference or throughput.
- Maintains 3 state flags (`out_valid`, `skid_valid`, `ram_valid`) with the strict invariant:
  `adapter_occ = out_valid + skid_valid + ram_valid ≤ 2`
- Issues a speculative prefetch (`core_rd_en = !core_empty && !rd_rst_busy && (next_occ < 2)`) whenever the 2-entry pipeline has room, sustaining 1 word/cycle continuous reads with zero bubbles.
- Conserves total read-side word count exactly: `rd_data_count = core_rd_data_count + adapter_occ`.
- As with Xilinx FIFO Generator FWFT mode (PG057), the 2-entry prefetch buffer adds `+2` read words of effective capacity (`WRITE_DEPTH + 2` for 1:1 width).

### 2.6 Timing Constraints (`constraints/config_fifo_cdc.tcl`)
- Rather than applying a blanket `set_false_path` between `wclk` and `rclk` (which allows unbounded routing skew across Gray-code bits and can break single-bit-change CDC assumptions), `config_fifo_cdc.tcl` applies:
  - `set_max_delay -datapath_only` bounded to `min(T_wclk, T_rclk)` on `u_wptr_ctrl/wptr_reg* → u_sync_w2r/sync_pipe_reg[0]*` and `u_rptr_ctrl/rptr_reg* → u_sync_r2w/sync_pipe_reg[0]*`.
  - `set_false_path` strictly scoped to the async reset clear pins (`u_*rst_sync/rst_pipe_reg*/CLR`) and the Gray-protected Distributed LUT-RAM array crossing (`u_mem/*G_LUTRAM.mem_reg* → u_mem/*G_LUTRAM.rdata_q_reg*`).

---

## 3. Real-Hardware CDC Depth Margin Analysis

Textbook FIFO depth formulas [3] compute steady-state worst-case accumulation assuming **zero pointer synchronization latency**:

- Formula: `D_min = B - floor(B × T_wr_eff / T_rd_eff)` (where `B` is the worst-case burst length).
- Examples: Case 1 (`80 → 50 MHz`, `B = 120`, 0 idle) yields `D_min = 45`; Case 5 (`30 → 50 MHz`, `B = 120`, 0 idle) and Case 7 (`30 → 30 MHz`) yield `D_min = 1`.

In real asynchronous FPGA hardware, pointer crossing incurs a finite **round-trip CDC + prefetch latency**:
1. **Write-to-read visibility delay (`T_w2r`)**: `wptr` register + `SYNC_STAGES` flip-flops in `rclk` + synchronous BRAM/FWFT prefetch (for `Config_ip_fifo`, `~2 wclk + 4 rclk`; for Xilinx `fifo_generator` v13.2 BRAM FWFT, `~1–2 rclk` longer). During `T_w2r`, writes continue arriving before the first read can begin, adding `ceil(T_w2r / T_wr_eff)` words to peak occupancy.
2. **Read-to-write space release delay (`T_r2w`)**: Even when `f_rclk ≥ f_wclk` (Cases 5 & 7), if `WRITE_DEPTH` is smaller than the in-flight words accumulated over `T_w2r + T_r2w`, `full` will transiently assert and stall the writer!

Our UVM 1.2 & Vivado XSim measurements confirm this directly on both `Config_ip_fifo` and Xilinx `fifo_generator` v13.2:
- **Case 5 (`30 → 50 MHz`, `D_min = 1`)**: `Config_ip_fifo` peaks at **4 words** (`Xilinx = 6 words`); at `WRITE_DEPTH = 4` the write side stalls due to `T_r2w` delay, whereas `WRITE_DEPTH = 16` achieves 0 stalls (the exact engineering reason Xilinx FIFO Generator sets minimum asynchronous depth to `16`).
- **Case 1 (`80 → 50 MHz`, `D_min = 45`)**: `Config_ip_fifo` peaks at **50 words** (`Xilinx = 52 words`) — `+5` to `+7` words above textbook `45`, safely fitting in `WRITE_DEPTH = 64`.
- **Practical Sizing Rule**: Always round up `D_min + ceil((T_w2r + T_r2w) / T_wr_eff)` to the next power of 2 (and at least `16` for dual-clock streaming).

---

## References

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.
