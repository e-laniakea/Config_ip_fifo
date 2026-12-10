# Config_ip_fifo

[English](README.md) | [中文文档](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![HDL: Verilog-2001](https://img.shields.io/badge/HDL-Verilog--2001-0E7490.svg)](#directory-structure)
[![UVM 1.2](https://img.shields.io/badge/UVM%201.2-17%2F17%20Pass%20(100%25%20Cov)-16A34A.svg)](#verification)
[![Artix-7](https://img.shields.io/badge/Vivado-Artix--7%20Synthesized-EA580C.svg)](#benchmark-vs-xilinx-fifo-generator-v132)

Configurable synchronous and asynchronous FIFO IP in Verilog-2001, with an AXI4-Stream wrapper, UVM 1.2 testbench, Vivado CDC Tcl constraints, and Artix-7 benchmarks against Xilinx `fifo_generator` v13.2.

## Features

- **Async & Sync Modes**: Dual-clock Gray-code CDC (`FIFO_ASYNC = 1`) or single-clock synchronous (`FIFO_ASYNC = 0`)
- **Flexible RAM Mapping**: Infers Block RAM or distributed LUT-RAM (`MEM_TYPE = "AUTO" | "BRAM" | "LUTRAM"`)
- **Standard & FWFT**: 1-cycle Standard read or 0-cycle FWFT output (`FWFT_MODE = 0 | 1`)
- **Width Conversion**: `1:1`, `1:2`, `2:1`, `1:4`, `4:1`, `1:8`, `8:1` ratios with MSB/LSB lane order (`FIRST_WORD_MSB`)
- **Status, AXI4-Stream & CDC**: Full flag/count suite, reset synchronizer (`wr_rst_busy`/`rd_rst_busy`), `config_fifo_axis.v`, and `constraints/config_fifo_cdc.tcl`

Architecture details are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Quick Start

Requires ModelSim SE-64, Vivado 2022.2, Icarus Verilog, and Python 3 (`numpy`, `matplotlib`) on Windows PowerShell:

```powershell
.\scripts\run_uvm.ps1 -TestName ALL                          # 17 UVM 1.2 tests
.\scripts\run_sweep.ps1                                      # 26 FIFO configs + AXI4-Stream test
vivado -mode batch -source bench\vivado\check_cdc.tcl        # Standalone & nested Vivado CDC check
.\scripts\run_benchmark.ps1                                  # Xilinx XSim + Artix-7 OOC synth + charts
```

For Vivado synthesis of async instances, `source constraints/config_fifo_cdc.tcl` after `create_clock` (call `current_instance <fifo_inst>` first when nested inside a wrapper).

## Parameters & Instantiation

| Parameter | Default | Description |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1`: dual-clock async (Gray CDC); `0`: single-clock sync (`wclk`) |
| `WRITE_WIDTH` / `READ_WIDTH` | `32` / `32` | Port widths; ratio in `{1, 2, 4, 8}` either direction (`DATA_WIDTH` multiple of 8 on AXI4-Stream) |
| `WRITE_DEPTH` | `64` | Write-side depth (`WRITE_DEPTH / WRITE_RATIO` must be power of 2, `>= 4`) |
| `FWFT_MODE` | `0` | `0`: Standard (1-cycle read); `1`: FWFT (0-cycle read, `+2` prefetch stages counted on read side) |
| `SYNC_STAGES` | `2` | CDC & reset synchronizer stages (`>= 2`, `ASYNC_REG = "TRUE"`) |
| `PROG_FULL_THRESH` | `(WRITE_DEPTH * 3) / 4` | Programmable full threshold (`1 .. WRITE_DEPTH`) |
| `PROG_EMPTY_THRESH` | `READ_DEPTH / 4` | Programmable empty threshold (`0 .. READ_DEPTH - 1`) |
| `MEM_TYPE` | `"AUTO"` | `"AUTO"` (BRAM if bits `>= BRAM_THRESHOLD_BITS`), `"BRAM"`, or `"LUTRAM"` |
| `FIRST_WORD_MSB` | `1` | Asymmetric lane order (`1`: MSB-first [4], `0`: LSB-first) |
| `RESET_SYNC_EN` | `1` | `1`: built-in async-assert / sync-deassert reset bridge (`0` assumes external synchronous resets) |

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
    .MEM_TYPE          ("BRAM")
) u_fifo (
    .wclk          (wclk),          .rclk          (rclk),
    .wrst_n        (wrst_n),        .rrst_n        (rrst_n),
    .wr_en         (wr_en),         .rd_en         (rd_en),
    .din           (din_32b),       .dout          (dout_256b),
    .full          (full),          .empty         (empty),
    .almost_full   (almost_full),   .almost_empty  (almost_empty),
    .prog_full     (prog_full),     .prog_empty    (prog_empty),
    .wr_ack        (wr_ack),        .valid         (valid),
    .overflow      (overflow),      .underflow     (underflow),
    .wr_rst_busy   (wr_rst_busy),   .rd_rst_busy   (rd_rst_busy),
    .wr_data_count (wr_data_count), .rd_data_count (rd_data_count)
);
```

## Directory Structure

```text
Config_ip_fifo/
├── rtl/                 # config_fifo, config_fifo_axis, pointers, SDP RAM, FWFT, CDC/reset sync
├── constraints/         # Scoped Vivado CDC Tcl timing constraints (config_fifo_cdc.tcl)
├── tb/
│   ├── uvm/             # UVM 1.2 env, golden scoreboard, coverage, depth & stress tests
│   └── sweep/           # 26-config parameter sweep + AXI4-Stream test
├── bench/               # Xilinx XSim, check_cdc.tcl, Artix-7 OOC synth scripts + Python plotter
├── scripts/             # PowerShell runners (run_uvm.ps1, run_sweep.ps1, run_benchmark.ps1)
├── results/             # Raw CSV metrics and sweep pass log
└── docs/                # Architecture notes (EN/CN) and comparison figures
```

## Verification

- **UVM 1.2 (ModelSim SE-64 10.5)**: `17/17` tests pass, `0` assertion errors, `100.00%` functional coverage on `fifo_stress_flags_test` (full/empty/almost/prog flags, overflow/underflow, wrap-around, mid-flight reset recovery), covering all depth cases in [3], asymmetric `32<->256`, and sync mode.
- **Parameter Sweep**: `27/27` pass (`26` `config_fifo` combinations across async/sync, Standard/FWFT, BRAM/LUTRAM, ratios `1:1..1:8`/`8:1`, `SYNC_STAGES = 2|3`, `MSB = 1|0`, plus `config_fifo_axis` under random stalls/backpressure, sync `m_axis_aresetn`, and `RESET_SYNC_EN = 0` reset checks). Log: [results/sweep_summary.txt](results/sweep_summary.txt).
- **Vivado CDC Check**: `vivado -mode batch -source bench/vivado/check_cdc.tcl` verifies Gray-pointer path constraints and LUTRAM leaf `set_false_path` coverage on both standalone (`config_fifo`) and nested (`config_fifo_axis`) builds.

## Benchmark vs. Xilinx FIFO Generator v13.2

### 1. Behavioral Simulation (Depth Cases [3], Async BRAM FWFT)

Both cores ran under identical clocks, phase offsets, burst lengths, and idle cycles (`Config_ip_fifo` in ModelSim UVM; Xilinx `fifo_generator` v13.2 with `Enable_Safety_Circuit = true` in Vivado XSim). Raw CSV: [results/depth_cases_metrics.csv](results/depth_cases_metrics.csv).

![Depth case behavioral comparison](docs/images/depth_cases_comparison.png)

| Case [3] | Formula Min | Depth | `Config_ip_fifo` Peak | Xilinx Peak | `Config_ip_fifo` 1st Lat (ns) | Xilinx 1st Lat (ns) |
|---|---:|---:|---:|---:|---:|---:|
| Case 1 (80->50 MHz, 0/0 idle, B=120) | 45 | 64 | **50** | 52 | **105.00** | 144.25 |
| Case 3 (80->50 MHz, 50%/25%, B=120) | 83 | 128 | **84** | 84 | **105.00** | 145.25 |
| Case 5 (30->50 MHz, 0/0 idle, B=120) | 1 | 16 | **4** | 6 | **113.32** | 158.31 |
| Case 6 (30->50 MHz, 1/3 idle, B=120) | 20 | 32 | **22** | 22 | **113.32** | 155.81 |
| Case 7 (30->30 MHz, phase shift, B=120) | 1 | 16 | **7** | 8 | **200.00** | 245.04 |
| Case 8 (50->50 MHz, 1/3 idle, B=120) | 60 | 64 | **62** | 62 | **120.00** | 146.30 |
| Case 9 (100 MHz, B=160, 8/10 read) | 32 | 64 | **37** | 38 | **60.00** | 73.70 |
| Case 10 (25->100 MHz, 25% win, B=100) | 75 | 128 | **74** | 75 | **2950.00** | 2967.10 |

- `Config_ip_fifo` has 1-2 fewer `rclk` cycles of write-to-read CDC latency (18%-28% lower on Cases 1-9) and 1-2 words lower peak occupancy.
- Both cores exceed the ideal formula on fast streaming cases because of CDC round-trip delay (`T_w2r + T_r2w`), requiring depth `>= 16` even when `f_rclk >= f_wclk`.

### 2. Artix-7 OOC Synthesis (Vivado 2022.2, `xc7a35tcpg236-1`, 100 MHz)

Matched flags enabled on both cores (`almost_*`, `prog_*`, `data_count`, `valid`, `wr_ack`, `overflow`, `underflow`, reset safety). Raw CSV: [results/hardware_metrics.csv](results/hardware_metrics.csv).

![Artix-7 OOC synthesis comparison](docs/images/hardware_comparison.png)

| Configuration | Core | LUTs (Logic/Mem) | FFs | BRAM Tiles (R18 Eq.) | WNS (ns) | Est. Fmax (MHz) |
|---|---|---:|---:|---:|---:|---:|
| **A**: Async BRAM Std `32x512` | `Config_ip_fifo` | **89** (89/0) | **112** | **0.5 (1)** | +4.084 | 169.03 |
| **A**: Async BRAM Std `32x512` | Xilinx v13.2 | 142 (139/3) | 217 | 0.5 (1) | +6.715 | **304.41** |
| **B**: Async BRAM FWFT `32x512` | `Config_ip_fifo` | **128** (128/0) | **176** | **0.5 (1)** | +4.408 | 178.83 |
| **B**: Async BRAM FWFT `32x512` | Xilinx v13.2 | 142 (139/3) | 261 | 0.5 (1) | +6.614 | **295.33** |
| **C**: Async LUTRAM FWFT `32x64` | `Config_ip_fifo` | 152 (108/44) | **178** | **0.0 (0)** | +4.868 | 194.86 |
| **C**: Async LUTRAM FWFT `32x64` | Xilinx v13.2 | **143** (99/44) | 220 | 0.0 (0) | +7.031 | **336.81** |
| **D**: Async BRAM FWFT `32->256` (`D=2048`) | `Config_ip_fifo` | 361 (361/0) | 620 | **4.0 (8)** | +4.378 | 177.87 |
| **D**: Async BRAM FWFT `32->256` (`D=2048`) | Xilinx v13.2 | **150** (147/3) | **493** | 4.0 (8) | +6.614 | **295.33** |
| **E**: Sync BRAM FWFT `32x512` | `Config_ip_fifo` | 139 (139/0) | **116** | **0.5 (1)** | +3.917 | 164.39 |
| **E**: Sync BRAM FWFT `32x512` | Xilinx v13.2 | **92** (92/0) | 134 | 0.5 (1) | +6.614 | **295.33** |

- **Memory**: Exact BRAM (`1` / `8` `RAMB18E1`) and LUT-RAM (`44`) match across all 5 configs with pure portable RTL.
- **Logic**: Symmetric async BRAM uses 37% fewer LUTs / 48% fewer FFs in Standard mode and 10% fewer LUTs / 33% fewer FFs in FWFT mode.
- **Trade-off**: Computing cycle-aligned counts/flags in 1 cycle caps post-synth Fmax at `164-195 MHz` (plus 256-bit FWFT skid muxes in Config D), whereas Xilinx pipelines `gray2bin` and absorbs an output stage into hard BRAM `DOA_REG` (`295-337 MHz`, at +1-2 cycles higher latency and vendor lock-in).

## References

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

## License

[MIT License](LICENSE)
