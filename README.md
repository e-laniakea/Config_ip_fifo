# Config_ip_fifo

[English](README.md) · [中文](README_CN.md) · [MIT](LICENSE)

Synthesizable Verilog-2001 synchronous and asynchronous FIFO (`config_fifo`) with an AXI4-Stream wrapper (`config_fifo_axis`). Supports Standard (1-cycle) and FWFT (0-cycle) reads, symmetric and 1:2 / 1:4 / 1:8 width ratios in both directions, BRAM/LUTRAM inference, optional 1-cycle status pipelining (`HIGH_PERFORMANCE`), and a Vivado 2022.2 Artix-7 35T demo in [`demo/`](demo/README.md).

## Usage & Parameters

- `FIFO_ASYNC=1` uses Gray-code CDC pointers with dual reset bridges; `FIFO_ASYNC=0` runs on `wclk` (`s_axis_aclk` in AXIS mode). Reset both AXIS ports on startup; during operation, asserting either `s_axis_aresetn` or `m_axis_aresetn` alone flushes queued entries.
- `FWFT_MODE=1` exposes two read-side prefetch slots (total equal-width capacity `DEPTH+2`, included in `rd_data_count`).
- `HIGH_PERFORMANCE=1` registers counters and `almost`/`prog` flags by one clock for higher Fmax while leaving `full`, `empty`, `valid`, and data latency unchanged.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for CDC and asymmetric lane-packing details.

| Parameter | Default | Description |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1`: dual-clock async (Gray CDC); `0`: single-clock (`wclk` / `wrst_n`) |
| `WRITE_WIDTH` / `READ_WIDTH` | `32` / `32` | Total write/read bits match; width ratio `{1, 2, 4, 8}` (`DATA_WIDTH` in bytes on AXIS) |
| `WRITE_DEPTH` | `64` | Group depth (`WRITE_DEPTH / WRITE_RATIO`) is power of 2, `>= 4` |
| `FWFT_MODE` | `0` | `0`: Standard (1-cycle read); `1`: FWFT (0-cycle read) |
| `SYNC_STAGES` | `2` | CDC and reset synchronizer stages (`>= 2`) |
| `PROG_FULL_THRESH` | `3*WRITE_DEPTH/4` | `1 .. WRITE_DEPTH` |
| `PROG_EMPTY_THRESH` | `READ_DEPTH/4` | `0 .. READ_DEPTH-1` |
| `MEM_TYPE` | `AUTO` | `AUTO`, `BRAM`, or `LUTRAM` |
| `BRAM_THRESHOLD_BITS` | `4096` | `AUTO` selects BRAM at or above this total bit size |
| `FIRST_WORD_MSB` | `1` | `1`: high lane first, `0`: low lane first |
| `RESET_SYNC_EN` | `1` | `1`: built-in reset bridges; `0`: requires external synchronized resets on both domains |
| `HIGH_PERFORMANCE` | `0` | `1`: registers status counts and `almost`/`prog` flags (also supported on AXIS) |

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

## CDC Constraints & Place-and-Route

After `create_clock`, run `source constraints/config_fifo_cdc.tcl` inside each async FIFO instance to apply `set_max_delay -datapath_only` and `set_bus_skew` on both Gray buses (AXIS wrapper example in [`bench/vivado/check_cdc.tcl`](bench/vivado/check_cdc.tcl)). Measured Vivado 2022.2 Artix-7 (`xc7a35tcpg236-1`, `wclk=10 ns`, `rclk=7 ns`, `7 ns` skew budget) routed timing ([`results/route_metrics.csv`](results/route_metrics.csv), [`results/cdc_summary.txt`](results/cdc_summary.txt)):

| Top and depth | Bits per direction | Write-to-read skew | Read-to-write skew | WNS (ns) | WHS (ns) |
|---|---:|---:|---:|---:|---:|
| `config_fifo_64` | 7 | 1.028 ns | 1.174 ns | +1.857 | +0.096 |
| `config_fifo_axis_64` | 7 | 0.655 ns | 0.750 ns | +2.858 | +0.108 |
| `config_fifo_axis_512` | 10 | 0.894 ns | 1.279 ns | +2.216 | +0.090 |

## Vivado 2022.2 Board Demo

Open [`demo/prj/fifo_demo.xpr`](demo/prj/fifo_demo.xpr) for the DaVinci Pro A7-A 35T (`xc7a35tfgg484-2`, PLL clocks 50/75/100 MHz), or rebuild in `demo/` with `vivado -mode batch -source build.tcl` and check locally via `python -B demo/sim/check.py`. Eleven bitstreams matched simulation across 293 base checks and 2,804 added steps (39,866 exchanges; 8 AXI4-Stream BRAM/LUTRAM profiles).

See [demo/README.md](demo/README.md), [demo/STANDALONE.md](demo/STANDALONE.md), [demo/rev4/README.md](demo/rev4/README.md), [results/rev4/board.csv](results/rev4/board.csv), and [demo/measurements/groups.csv](demo/measurements/groups.csv).

## Benchmark vs. Xilinx FIFO Generator v13.2

Behavioral depth simulations ([`results/depth_cases_metrics.csv`](results/depth_cases_metrics.csv)) compare 32-bit async BRAM FWFT in ModelSim vs. Vivado XSim (`Case10` delays read start by 300 clocks; columns list `Config_ip_fifo / Xilinx`):

| Case [3] | Depth | Peak occupancy | First latency (ns) | Transfers per side |
|---|---:|---:|---:|---:|
| `Case1_80to50MHz_NoIdle` | 64 | 50 / 52 | 104.250 / 144.250 | 120 |
| `Case3_80to50MHz_Duty50_25` | 128 | 84 / 84 | 105.250 / 145.250 | 120 |
| `Case5_30to50MHz_NoIdle` | 16 | 4 / 6 | 111.657 / 158.313 | 120 |
| `Case6_30to50MHz_Idle1_3` | 32 | 22 / 22 | 109.157 / 155.813 | 120 |
| `Case7_30to30MHz_PhaseShift` | 16 | 6 / 8 | 178.370 / 245.038 | 120 |
| `Case8_50to50MHz_Idle1_3` | 64 | 61 / 62 | 106.300 / 146.300 | 120 |
| `Case9_100MHz_Burst160_8of10` | 64 | 36 / 38 | 53.700 / 73.700 | 160 |
| `Case10_25to100MHz_25pctWin` | 128 | 75 / 75 | 2987.100 / 2967.100 | 100 |

![FWFT depth cases comparison](docs/images/depth_cases_comparison.png)

Vivado 2022.2 Artix-7 (`xc7a35tcpg236-1`) 100 MHz OOC synthesis ([`results/hardware_metrics.csv`](results/hardware_metrics.csv); columns list `default / pipelined (HIGH_PERFORMANCE=1) / Xilinx`):

| Configuration | LUTs | FFs | Estimated MHz |
|---|---:|---:|---:|
| `async_bram_std_32x512` | 89 / 99 / 142 | 112 / 132 / 217 | 169.03 / 230.95 / 304.41 |
| `async_bram_fwft_32x512` | 128 / 132 / 142 | 176 / 198 / 261 | 178.83 / 217.82 / 295.33 |
| `async_lutram_fwft_32x64` | 152 / 152 / 143 | 178 / 194 / 220 | 194.86 / 245.64 / 336.81 |
| `async_asym_32to256_bram_fwft` | 361 / 369 / 150 | 620 / 643 / 493 | 177.87 / 223.76 / 295.33 |
| `sync_bram_fwft_32x512` | 139 / 107 / 92 | 116 / 108 / 134 | 164.39 / 163.83 / 295.33 |

![Artix-7 OOC synthesis comparison](docs/images/hardware_comparison.png)

## Verification & Quick Start

- ModelSim SE-64 10.5 UVM 1.2 ([`results/uvm_summary.txt`](results/uvm_summary.txt)): 17 tests pass in both `HIGH_PERFORMANCE=0` and `1` modes (100% write/read flag coverage and 91.67% total stress coverage with phase-offset clocks).
- Sweeps & reset suites: 26 native + AXIS configurations pass in ModelSim ([`results/sweep_summary.txt`](results/sweep_summary.txt)), 224 configurations pass in Icarus ([`results/matrix_summary.txt`](results/matrix_summary.txt)), and 8 independent AXIS reset sequences pass ([`results/axis_reset_summary.txt`](results/axis_reset_summary.txt)).
- Formal & mutation: Yosys temporal induction ([`results/formal_summary.txt`](results/formal_summary.txt)) and 15/15 mutation checks ([`results/mutation_summary.txt`](results/mutation_summary.txt)) pass.

```powershell
.\scripts\run_sweep.ps1
.\scripts\run_uvm.ps1 -TestName ALL -HighPerformance 1 -MetricsFile build/uvm_depth_metrics_hp.csv
python scripts/run_matrix.py
python scripts/run_axis_reset.py
python scripts/run_formal.py
python scripts/run_mutation.py
vivado -mode batch -source bench/vivado/check_cdc.tcl -tclargs route
.\scripts\run_benchmark.ps1
```

## References & License

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

Released under the [MIT License](LICENSE).
