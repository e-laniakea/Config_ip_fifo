# Config_ip_fifo

[English](README.md) | [中文文档](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![HDL: Verilog-2001 | SystemVerilog](https://img.shields.io/badge/HDL-Verilog--2001%20%7C%20SystemVerilog-0E7490.svg)](#repository-structure)
[![Verification: UVM 1.2 (100% Cov)](https://img.shields.io/badge/Verification-UVM%201.2%20(100%25%20Cov)-16A34A.svg)](#verification-summary)
[![FPGA: Artix-7 Synthesized](https://img.shields.io/badge/FPGA-Artix--7%20Synthesized-EA580C.svg)](#artix-7-ooc-synthesis-vs-xilinx-fifo-generator-v132)

A production-grade, vendor-neutral, fully configurable **Synchronous / Asynchronous FIFO RTL IP** in pure Verilog-2001, implementing Clifford E. Cummings' SNUG 2002 Rev 1.2 Gray Style #2 CDC architecture with true FPGA Block RAM (`RAMB18E1`/`RAMB36E1`) and Distributed LUT-RAM inference, zero-bubble First-Word-Fall-Through (FWFT), asymmetric width conversion (`1:1`, `1:2`, `2:1`, `1:4`, `4:1`, `1:8`, `8:1`), reset synchronization with `rst_busy` safety gating, an AXI4-Stream wrapper (`config_fifo_axis`), a layered **UVM 1.2** verification suite covering all scenarios in *FIFO Depth Calculation Made Easy*, and head-to-head **Vivado 2022.2 Xilinx FIFO Generator v13.2** simulation & Artix-7 synthesis benchmarks.

---

## Key Features

- **Unified Sync / Async Architecture (`FIFO_ASYNC = 0 | 1`)**:
  - Async mode uses Cummings Style #2 dual binary+Gray pointers with parameterized `SYNC_STAGES ≥ 2` CDC synchronizers (`ASYNC_REG = "TRUE"`, `SHREG_EXTRACT = "NO"`).
  - Sync mode automatically prunes CDC synchronizers at elaboration via `generate` blocks for 0-cycle pointer visibility.
- **True FPGA BRAM & LUT-RAM Inference (`MEM_TYPE = "AUTO" | "BRAM" | "LUTRAM"`)**:
  - Synchronous Simple Dual-Port RAM (`fifo_mem.v`) infers exact `RAMB18E1`/`RAMB36E1` tiles matching Xilinx FIFO Generator (`0.5` BRAM tile for `32×512`, `4.0` BRAM tiles for `32→256` `2048`-deep) — fixing the combinational-read BRAM blockage found in legacy RTL.
- **Standard (1-cycle) & Zero-Bubble FWFT (0-cycle) Modes (`FWFT_MODE = 0 | 1`)**:
  - 2-entry skid/prefetch adapter (`fifo_fwft_adapter.v`) delivers 100% continuous throughput over synchronous BRAM with exact read-word conservation (`rd_data_count = core_rd_data_count + adapter_occ`).
- **Symmetric & Asymmetric Port Widths (`1:1` up to `1:8` and `8:1`)**:
  - Configurable lane packing order (`FIRST_WORD_MSB = 1` matches Xilinx PG057; `0` selects LSB-first).
- **Complete Production Flag & Safety Suite**:
  - Cycle-aligned `wr_data_count` / `rd_data_count` (zero 1-cycle skew vs `full`/`empty`), `almost_full`, `almost_empty`, programmable `prog_full` / `prog_empty`, `wr_ack`, `valid`, `overflow`, `underflow`, and async-assert / sync-deassert reset bridge (`wr_rst_busy` / `rd_rst_busy`).
- **Standard AXI4-Stream CDC Wrapper (`config_fifo_axis.v`)**:
  - Ready-to-use `s_axis_*` / `m_axis_*` FIFO carrying `{tuser, tlast, tkeep, tdata}` with zero bubbles under arbitrary stalls and backpressure.
- **Scoped Vivado CDC Constraints (`constraints/config_fifo_cdc.xdc`)**:
  - Applies `set_max_delay -datapath_only` bounded by `min(T_wclk, T_rclk)` on Gray-coded pointer crossings rather than unsafe blanket `set_false_path`.

For a detailed audit of the legacy FIFO codebases against Cummings' `cdc.pdf` and module-level microarchitecture diagrams, see **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** ([中文架构说明](docs/ARCHITECTURE_CN.md)).

---

## Repository Structure

```text
Config_ip_fifo/
├── LICENSE                             # MIT License
├── README.md                           # English documentation
├── README_CN.md                        # Chinese documentation
├── rtl/
│   ├── config_fifo.v                   # Top-level configurable Sync/Async FIFO IP
│   ├── config_fifo_axis.v              # AXI4-Stream CDC/Data FIFO wrapper
│   ├── fifo_wptr_ctrl.v                # Cummings Style #2 write pointer & flag controller
│   ├── fifo_rptr_ctrl.v                # Cummings Style #2 read pointer & flag controller
│   ├── fifo_mem.v                      # Synchronous SDP asymmetric BRAM / LUT-RAM array
│   ├── fifo_fwft_adapter.v             # Zero-bubble 2-entry prefetch/skid FWFT adapter
│   ├── fifo_cdc_sync.v                 # N-stage ASYNC_REG Gray-pointer CDC synchronizer
│   └── fifo_rst_sync.v                 # Async-assert / sync-deassert reset bridge
├── constraints/
│   └── config_fifo_cdc.xdc             # Scoped Vivado set_max_delay CDC constraints
├── tb/
│   ├── uvm/
│   │   ├── fifo_if.sv                  # Dynamic-clock SV interface + protocol assertions
│   │   ├── fifo_uvm_pkg.sv             # UVM 1.2 agents, scoreboard, coverage & 11 test classes
│   │   └── uvm_tb_top.sv               # Parameterized UVM top-level harness
│   └── sweep/
│       ├── sweep_tb.sv                 # 26-configuration parameter-matrix regression
│       └── axis_tb.sv                  # AXI4-Stream random bubble & backpressure test
├── bench/
│   ├── vivado/
│   │   ├── xfifo_tb.sv                 # Xilinx FIFO Generator v13.2 PDF depth-case testbench
│   │   ├── xfifo_sim.tcl               # Vivado XSim batch runner for Xilinx FIFO IP
│   │   └── synth_compare.tcl           # Artix-7 OOC synthesis comparison (5 matched configs)
│   └── compare.py                      # Report parser, CSV exporter & figure generator
├── scripts/
│   ├── run_uvm.ps1                     # ModelSim UVM 1.2 regression runner (17 testcases)
│   ├── run_sweep.ps1                   # 27-config sweep + AXI4-Stream regression runner
│   └── run_benchmark.ps1               # End-to-end Xilinx comparison & plot runner
├── results/
│   ├── depth_cases_metrics.csv         # Measured PDF depth-case metrics (Ours vs Xilinx)
│   ├── hardware_metrics.csv            # Artix-7 OOC utilization & Fmax (Ours vs Xilinx)
│   └── sweep_summary.txt               # 27-configuration sweep pass log
└── docs/
    ├── ARCHITECTURE.md                 # Legacy audit & microarchitecture (English)
    ├── ARCHITECTURE_CN.md              # Legacy audit & microarchitecture (Chinese)
    └── images/
        ├── depth_cases_comparison.png  # PDF depth cases: occupancy & CDC latency plot
        └── hardware_comparison.png     # Artix-7 OOC LUT/FF/BRAM/Fmax comparison plot
```

---

## Parameters & Interfaces

### `config_fifo` Parameters

| Parameter | Default | Description |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1` = Dual-clock asynchronous (Gray CDC); `0` = Single-clock synchronous (`wclk` drives all logic) |
| `WRITE_WIDTH` | `32` | Write port data width in bits |
| `READ_WIDTH` | `32` | Read port data width in bits (width ratio `WRITE_WIDTH / READ_WIDTH` or inverse must be in `{1, 2, 4, 8}`) |
| `WRITE_DEPTH` | `64` | Write-side depth in words (`GROUP_DEPTH = WRITE_DEPTH / WRITE_RATIO` must be a power of 2 and `≥ 4`) |
| `FWFT_MODE` | `0` | `0` = Standard mode (1-cycle read latency); `1` = First-Word-Fall-Through (0-cycle read latency, `+2` prefetch capacity) |
| `SYNC_STAGES` | `2` | Flip-flop stages in Gray-pointer & reset synchronizers (`≥ 2`) |
| `PROG_FULL_THRESH` | `(WRITE_DEPTH × 3) / 4` | Programmable full threshold in write words (`1 .. WRITE_DEPTH`) |
| `PROG_EMPTY_THRESH` | `READ_DEPTH / 4` | Programmable empty threshold in read words (`0 .. READ_DEPTH - 1`) |
| `MEM_TYPE` | `"AUTO"` | `"AUTO"`, `"BRAM"`, or `"LUTRAM"` |
| `BRAM_THRESHOLD_BITS` | `4096` | Total bit capacity threshold for `"AUTO"` BRAM selection |
| `FIRST_WORD_MSB` | `1` | Asymmetric lane packing: `1` = MSB-first (matches Xilinx PG057), `0` = LSB-first |
| `RESET_SYNC_EN` | `1` | `1` = Enable async-assert / sync-deassert reset synchronizer + `wr_rst_busy` / `rd_rst_busy` gating |

### Instantiation Example

```verilog
config_fifo #(
    .FIFO_ASYNC        (1),
    .WRITE_WIDTH       (32),
    .READ_WIDTH        (256),
    .WRITE_DEPTH       (2048),
    .FWFT_MODE         (1),
    .SYNC_STAGES       (2),
    .PROG_FULL_THRESH  (1536),
    .PROG_EMPTY_THRESH (64),
    .MEM_TYPE          ("BRAM"),
    .FIRST_WORD_MSB    (1),
    .RESET_SYNC_EN     (1)
) u_fifo (
    .wclk          (wclk),
    .wrst_n        (wrst_n),
    .wr_en         (wr_en),
    .din           (din_32b),
    .full          (full),
    .almost_full   (almost_full),
    .prog_full     (prog_full),
    .wr_ack        (wr_ack),
    .overflow      (overflow),
    .wr_rst_busy   (wr_rst_busy),
    .wr_data_count (wr_data_count),

    .rclk          (rclk),
    .rrst_n        (rrst_n),
    .rd_en         (rd_en),
    .dout          (dout_256b),
    .valid         (valid),
    .empty         (empty),
    .almost_empty  (almost_empty),
    .prog_empty    (prog_empty),
    .underflow     (underflow),
    .rd_rst_busy   (rd_rst_busy),
    .rd_data_count (rd_data_count)
);
```

---

## Verification Summary

### 1. UVM 1.2 Verification Suite (`17/17` Testcases Passed, `100.00%` Functional Coverage)
Executed with ModelSim SE-64 10.5 (`./scripts/run_uvm.ps1 -TestName ALL`):
- **All 8 distinct workloads from *FIFO Depth Calculation Made Easy* (Cases 1–10)**: 100% bit-exact data integrity, 0 protocol assertion errors, 0 overflow/underflow, and 0 write-full stalls.
- **Flag, Overflow/Underflow, Wrap-Around & Mid-Flight Reset Recovery (`fifo_stress_flags_test`)**: Tested in both `FWFT_MODE = 1` (verified actual capacity `32 + 2 = 34` words) and `FWFT_MODE = 0` (`32` words), achieving **`100.00%` functional coverage** (`wr = 100%`, `rd = 100%`, `events = 100%`).
- **Asymmetric Widths (`fifo_asym_test`)**: Verified `32 → 256` (`D = 256`) and `256 → 32` (`D = 32`) in both FWFT and Standard modes with full fill/drain and 2× concurrent streaming.
- **Single-Clock Synchronous Mode (`fifo_sync_test`)**: Verified `FIFO_ASYNC = 0` in both FWFT and Standard modes.

### 2. Parameter-Matrix & AXI4-Stream Regression (`27/27` Configurations Passed)
Executed with `./scripts/run_sweep.ps1` (full log in [results/sweep_summary.txt](results/sweep_summary.txt)):
- **26 `config_fifo` configurations** covering Async/Sync, Standard/FWFT, BRAM/LUT-RAM, `SYNC_STAGES = 2 | 3`, `FIRST_WORD_MSB = 1 | 0`, and all width ratios (`8→8`, `32→32`, `16→32`, `32→16`, `16→64`, `64→16`, `32→256`, `256→32`).
- **`config_fifo_axis`**: 200-beat randomized burst with upstream bubbles, downstream backpressure, and `{tuser, tlast, tkeep, tdata}` bit-exact verification.

---

## Benchmarks vs. Xilinx Vivado 2022.2 FIFO Generator v13.2

### Behavioral Comparison on `fifodepthcalculationmadeeasy2.pdf` Workloads

Both `Config_ip_fifo` (UVM 1.2) and Xilinx `fifo_generator` v13.2 (`Independent_Clocks_Block_RAM`, `First_Word_Fall_Through`, `Enable_Safety_Circuit = true`, Vivado XSim) were driven with identical clock frequencies, phase offsets, burst lengths, and idle patterns. Full data: [results/depth_cases_metrics.csv](results/depth_cases_metrics.csv).

![Behavioral comparison on PDF depth cases](docs/images/depth_cases_comparison.png)

| Case (`fifodepthcalculationmadeeasy2.pdf`) | PDF Min Depth | Tested Depth | `Config_ip_fifo` Peak Occ | Xilinx FIFO Peak Occ | `Config_ip_fifo` 1st-Word Lat (ns) | Xilinx FIFO 1st-Word Lat (ns) |
|---|---:|---:|---:|---:|---:|---:|
| Case 1 (80 → 50 MHz, 0/0 idle, B=120) | 45 | 64 | **50** | 52 | **105.00** | 144.25 |
| Case 3 (80 → 50 MHz, 50%/25%, B=120) | 83 | 128 | **84** | 84 | **105.00** | 145.25 |
| Case 5 (30 → 50 MHz, 0/0 idle, B=120) | 1 | 16 | **4** | 6 | **113.32** | 158.31 |
| Case 6 (30 → 50 MHz, 1/3 idle, B=120) | 20 | 32 | **22** | 22 | **113.32** | 155.81 |
| Case 7 (30 → 30 MHz, phase shift, B=120) | 1 | 16 | **7** | 8 | **200.00** | 245.04 |
| Case 8 (50 → 50 MHz, 1/3 idle, B=120) | 60 | 64 | **62** | 62 | **120.00** | 146.30 |
| Case 9 (100 MHz, B=160, 8/10 read) | 32 | 64 | **37** | 38 | **60.00** | 73.70 |
| Case 10 (25 → 100 MHz, 25% read win, B=100) | 75 | 128 | **74** | 75 | **2950.00** | 2967.10 |

**Key Behavioral Takeaways**:
1. **1–2 Read Cycles Lower First-Word CDC Latency**: Across all continuous-read workloads (Cases 1–9), `Config_ip_fifo` achieves **18%–28% lower first-word write-to-read latency** than Xilinx `fifo_generator` v13.2 BRAM FWFT (e.g., `105.0 ns` vs `144.3 ns` on Case 1; `60.0 ns` vs `73.7 ns` on Case 9), reducing live peak occupancy by `1–2` words.
2. **Real Hardware CDC Depth Margin**: Textbook formulas ignore CDC round-trip delay (`T_w2r + T_r2w`). Both cores exhibit peak occupancy above textbook minimums (`+4` to `+7` words on fast streaming cases), demonstrating why dual-clock FIFOs require depth `≥ 16` even when `f_rclk ≥ f_wclk` (Cases 5 & 7).

---

### Artix-7 OOC Synthesis vs. Xilinx FIFO Generator v13.2

Synthesized Out-of-Context in **Vivado 2022.2** targeting **Artix-7 (`xc7a35tcpg236-1`)** with matching flags enabled (`almost_full`, `almost_empty`, `prog_full`, `prog_empty`, `data_count`, `valid`, `wr_ack`, `overflow`, `underflow`, reset safety) and 100 MHz (`10.0 ns`) clock constraints on all clock domains. Full data: [results/hardware_metrics.csv](results/hardware_metrics.csv).

![Artix-7 OOC synthesis comparison](docs/images/hardware_comparison.png)

| Configuration | Core | Slice LUTs | LUT Logic / Mem | Slice FFs | BRAM Tiles (RAMB18 Eq.) | WNS @ 100 MHz (ns) | Est. Fmax (MHz) |
|---|---|---:|---|---:|---:|---:|---:|
| **A**: Async BRAM Std `32×512` | `Config_ip_fifo` | **89** | `89 / 0` | **112** | **0.5 (1)** | +4.084 | 169.03 |
| **A**: Async BRAM Std `32×512` | Xilinx FIFO Gen v13.2 | 142 | `139 / 3` | 217 | 0.5 (1) | +6.715 | **304.41** |
| **B**: Async BRAM FWFT `32×512` | `Config_ip_fifo` | **128** | `128 / 0` | **176** | **0.5 (1)** | +4.408 | 178.83 |
| **B**: Async BRAM FWFT `32×512` | Xilinx FIFO Gen v13.2 | 142 | `139 / 3` | 261 | 0.5 (1) | +6.614 | **295.33** |
| **C**: Async LUTRAM FWFT `32×64` | `Config_ip_fifo` | 152 | `108 / 44` | **178** | **0.0 (0)** | +4.868 | 194.86 |
| **C**: Async LUTRAM FWFT `32×64` | Xilinx FIFO Gen v13.2 | **143** | `99 / 44` | 220 | 0.0 (0) | +7.031 | **336.81** |
| **D**: Async BRAM FWFT `32→256` (`D=2048`) | `Config_ip_fifo` | 361 | `361 / 0` | 620 | **4.0 (8)** | +4.378 | 177.87 |
| **D**: Async BRAM FWFT `32→256` (`D=2048`) | Xilinx FIFO Gen v13.2 | **150** | `147 / 3` | **493** | 4.0 (8) | +6.614 | **295.33** |
| **E**: Sync BRAM FWFT `32×512` | `Config_ip_fifo` | 139 | `139 / 0` | **116** | **0.5 (1)** | +3.917 | 164.39 |
| **E**: Sync BRAM FWFT `32×512` | Xilinx FIFO Gen v13.2 | **92** | `92 / 0` | 134 | 0.5 (1) | +6.614 | **295.33** |

**Hardware Trade-Off Analysis**:
- **Exact Memory Parity**: Across all 5 configurations, `Config_ip_fifo` infers the **exact same BRAM (`1` / `8` `RAMB18E1`) and Distributed RAM (`44` LUTRAM)** footprint as Xilinx `fifo_generator` v13.2 — in pure portable Verilog-2001 with zero vendor lock-in.
- **Smaller Logic Footprint on Symmetric Async BRAM**: `Config_ip_fifo` uses **37.3% fewer LUTs and 48.4% fewer FFs** on Async BRAM Standard (`89 LUT / 112 FF` vs `142 LUT / 217 FF`) and **9.9% fewer LUTs and 32.6% fewer FFs** on Async BRAM FWFT (`128 LUT / 176 FF` vs `142 LUT / 261 FF`).
- **Latency & Exactness vs. Fmax Trade-Off**: `Config_ip_fifo` evaluates exact cycle-aligned `wr_data_count` / `rd_data_count` / `prog_*` flags in a single cycle (~164–195 MHz post-synth on Artix-7 `-1`, well above 100–150 MHz system buses) with 1–2 cycles lower first-word CDC latency. Xilinx `fifo_generator` pipelines its internal `gray2bin` and BRAM `DOA_REG` stages (achieving ~295–337 MHz and lower LUTs on 256-bit wide FWFT output muxing) at the cost of higher FF count on symmetric configs, +1–2 cycles higher first-word latency, and proprietary primitive lock-in.

---

## Quick Start (Reproducing Verification & Benchmarks)

All scripts target Windows PowerShell (`5.1+`) with ModelSim SE-64 10.5, Vivado 2022.2, and Python 3.10 (`numpy`, `matplotlib`):

```powershell
# 1. Run full UVM 1.2 verification suite (all 17 testcases, 100% functional coverage)
.\scripts\run_uvm.ps1 -TestName ALL

# 2. Run 26-configuration parameter sweep + AXI4-Stream test (27 configs total)
.\scripts\run_sweep.ps1

# 3. Run full Xilinx FIFO Generator v13.2 XSim + Artix-7 OOC synthesis benchmark & regenerate charts
.\scripts\run_benchmark.ps1
```

---

## License

This project is licensed under the **[MIT License](LICENSE)** — free for commercial and non-commercial use with attribution.
