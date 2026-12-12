# Config_ip_fifo

[English](README.md) · [中文](README_CN.md) · [MIT](LICENSE)

## Vivado 2022.2 board demo

[Open fifo_demo.xpr](demo/prj/fifo_demo.xpr) · [Build and pinout](demo/README.md) · [Measured groups](demo/measurements/groups.csv) · [Case data](demo/measurements/comparison.csv)

Clone the full repository and open `demo/prj/fifo_demo.xpr` for the DaVinci Pro A7-A 35T (`xc7a35tfgg484-2`, 50 MHz). To rebuild in batch mode, run `vivado -mode batch -source build.tcl` inside `demo`. Run `python -B demo/sim/check.py` from the repository root for the local backend test.

Eleven regression images matched all 293 existing checks and 2,804 new steps. Eight AXI4-Stream profiles compare BRAM and LUTRAM. Gated-clock replay does not measure metastability rates. [Regression setup](demo/STANDALONE.md)

## Revision 4 · Artix-7 verification

On 2026-12-12, eleven new images matched the simulation references for [293 original cases and 2,804 additional steps](demo/rev4/README.md), counted separately. The [hardware index](results/rev4/board.csv) includes file digests for 39,866 request/response exchanges.

[Changes, integration and reproduction](demo/rev4/README.md) · [ModelSim reference](results/rev4/uvm.json) · [35T timing](demo/measurements/timing.txt) · [35T DRC](demo/measurements/drc.txt) · [Asymmetric BRAM OOC](results/rev4/ooc/summary.txt)

Revision 4 fixes the high-performance count when S reset follows the first stalled AXIS beat. BRAM control now uses synchronous addresses and lane selection. Drive write requests from synchronous logic and time both edges of the write clock. With a bypassed reset bridge, assert the coordinated external reset across a rising edge on each domain and release it synchronously. The older benchmark tables and images below describe their original builds. Their source hashes differ from this revision.

Synthesizable Verilog-2001 synchronous and asynchronous FIFO. `config_fifo` supports Standard and FWFT reads with width ratios of 1, 2, 4 or 8 in either direction. `config_fifo_axis` transports data, byte enables, last and user tags. Both tops keep existing ports and parameter order.

## Three integration choices

1. **Reset scope.** Reset both AXIS ports at startup. An S-only reset during operation flushes queued and unpresented data. A stalled beat already offered on M stays valid until accepted once or reset by M. Reset M and the downstream receiver to discard an entire packet. An M-only reset also flushes the internal FIFO.
2. **Status latency.** The appended `HIGH_PERFORMANCE` parameter defaults to 0. Setting it to 1 delays counts, almost and programmable flags by one local clock. Full, empty, write acknowledgement, read valid and data timing stay unchanged. Admission uses the immediate flags. Allow one extra clock of headroom for threshold-based throttling.
3. **Capacity.** `WRITE_DEPTH` counts write words. A Standard read returns one clock after acceptance. FWFT exposes the current valid word for immediate consumption. Two read slots allow equal-width FWFT and AXIS to hold up to `DEPTH+2` words. The write count tracks RAM occupancy. The read count includes the read slots. Asynchronous counts also reflect synchronizer latency.

See the [architecture and CDC guide](docs/ARCHITECTURE.md). AXIS data widths are whole bytes and `USER_WIDTH` is at least 1. In synchronous AXIS mode all registers use `s_axis_aclk`.

## Native parameters and example

| Parameter | Default | Meaning |
|---|---|---|
| `FIFO_ASYNC` | `1` | 1 dual clocks, 0 wclk and wrst_n only |
| `WRITE_WIDTH / READ_WIDTH` | `32 / 32` | Equal total bits, ratios as above |
| `WRITE_DEPTH` | `64` | Group depth in wider words is a power of two, at least 4 |
| `FWFT_MODE` | `0` | 0 Standard, 1 FWFT |
| `SYNC_STAGES` | `2` | Reset and pointer stages, minimum 2 |
| `PROG_FULL_THRESH` | `3*WRITE_DEPTH/4` | 1 to WRITE_DEPTH |
| `PROG_EMPTY_THRESH` | `READ_DEPTH/4` | 0 to READ_DEPTH−1 |
| `MEM_TYPE` | `AUTO` | AUTO, BRAM or LUTRAM |
| `BRAM_THRESHOLD_BITS` | `4096` | AUTO selects BRAM at or above this size |
| `FIRST_WORD_MSB` | `1` | 1 high lane first, 0 low lane first |
| `RESET_SYNC_EN` | `1` | 0 requires coordinated assertion and locally synchronized release |
| `HIGH_PERFORMANCE` | `0` | 1 pipelines status only, also supported on AXIS |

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

## Verification

- [ModelSim SE-64 10.5 UVM 1.2](results/uvm_summary.txt) passed 17 tests in each status mode. Coverage uses transfers accepted in each local domain. Asynchronous stress reached 100% on write and read flags and 75% on events, averaging 91.67%. The offset clocks had no coincident transfers. The synchronous tests exercised that event.
- The [ModelSim sweep](results/sweep_summary.txt) passed 26 native cases and AXIS. The [Icarus matrix](results/matrix_summary.txt) passed 224 configurations and explored 28 reachable states of the one-bit FWFT adapter. All eight [independent reset cases](results/axis_reset_summary.txt) passed.
- [Yosys temporal induction](results/formal_summary.txt) allowed arbitrary clock interleavings for Gray pointers, order and safety in Standard and FWFT modes. This proof uses depth 4, equal one-bit words, two synchronizer stages, LUTRAM, default status latency, bypassed reset bridges and common reset. [Mutation tests](results/mutation_summary.txt) detected 15/15 injected defects.

## Clocks and resets

After creating clocks, use `source constraints/config_fifo_cdc.tcl` within the asynchronous FIFO instance. Each Gray bus has a maximum datapath delay and a vector-wide skew bound. AXIS also has an M reset bridge. The [CDC script](bench/vivado/check_cdc.tcl) includes top-level constraints for that bridge.

The [standalone place-and-route exercise](results/route_metrics.csv) used Vivado 2022.2 and Artix-7 `xc7a35tcpg236-1`. Write and read periods were 10 and 7 ns. The skew limit was 7 ns. Timing columns are in ns.

| Top and depth | Bits per direction | Write to read skew | Read to write skew | WNS | WHS |
|---|---:|---:|---:|---:|---:|
| config_fifo_64 | 7 | 1.028 | 1.174 | 1.857 | 0.096 |
| config_fifo_axis_64 | 7 | 0.655 | 0.750 | 2.858 | 0.108 |
| config_fifo_axis_512 | 10 | 0.894 | 1.279 | 2.216 | 0.090 |

Each configuration retains two CDC-6 multi-bit warnings. The two depth-64 LUTRAM cases also have 32 and 38 CDC-15 read-enable warnings. [Endpoint counts and constraints](results/cdc_summary.txt) were checked. Review actual clocks, pins, minimum reset width, reset-domain timing and memory exclusion in the integrated design. This exercise uses example clock locations and omits board port placement and external delays.

## Depth and hardware measurements

All [eight depth cases](results/depth_cases_metrics.csv) use 32-bit asynchronous BRAM FWFT. ModelSim runs the custom core and XSim runs Xilinx FIFO Generator v13.2. Latency includes clock phase and read scheduling from first accepted write to first read. Case 10 delays reading by 300 read clocks. Paired columns list custom / Xilinx.

| Case | Depth | Peak occupancy | First latency ns | Transfers per side |
|---|---:|---:|---:|---:|
| Case1_80to50MHz_NoIdle | 64 | 50 / 52 | 104.250 / 144.250 | 120 |
| Case3_80to50MHz_Duty50_25 | 128 | 84 / 84 | 105.250 / 145.250 | 120 |
| Case5_30to50MHz_NoIdle | 16 | 4 / 6 | 111.657 / 158.313 | 120 |
| Case6_30to50MHz_Idle1_3 | 32 | 22 / 22 | 109.157 / 155.813 | 120 |
| Case7_30to30MHz_PhaseShift | 16 | 6 / 8 | 178.370 / 245.038 | 120 |
| Case8_50to50MHz_Idle1_3 | 64 | 61 / 62 | 106.300 / 146.300 | 120 |
| Case9_100MHz_Burst160_8of10 | 64 | 36 / 38 | 53.700 / 73.700 | 160 |
| Case10_25to100MHz_25pctWin | 128 | 75 / 75 | 2987.100 / 2967.100 | 100 |

![FWFT](docs/images/depth_cases_comparison.png)

The [100 MHz OOC synthesis](results/hardware_metrics.csv) compares five configurations. Columns list default / pipelined / Xilinx. Pipelining improved the asynchronous frequency estimates and slightly reduced the synchronous estimate. These estimates use WNS at 10 ns. Select the operating frequency from the routed target design.

| Configuration | LUT | FF | Estimated MHz |
|---|---:|---:|---:|
| async_bram_std_32x512 | 89 / 99 / 142 | 112 / 132 / 217 | 169.03 / 230.95 / 304.41 |
| async_bram_fwft_32x512 | 128 / 132 / 142 | 176 / 198 / 261 | 178.83 / 217.82 / 295.33 |
| async_lutram_fwft_32x64 | 152 / 152 / 143 | 178 / 194 / 220 | 194.86 / 245.64 / 336.81 |
| async_asym_32to256_bram_fwft | 361 / 369 / 150 | 620 / 643 / 493 | 177.87 / 223.76 / 295.33 |
| sync_bram_fwft_32x512 | 139 / 107 / 92 | 116 / 108 / 134 | 164.39 / 163.83 / 295.33 |

![Artix-7](docs/images/hardware_comparison.png)

## Reproduction

Run from the repository root with PowerShell, ModelSim SE-64, 64-bit GCC, Icarus, Vivado 2022.2, Python 3.10, NumPy, Matplotlib and Yosys or yowasp-yosys. The benchmark reruns simulation and synthesis by default. Reuse via `-SkipSim` or `-SkipSynth` checks source and artifact hashes.

```powershell
./scripts/run_sweep.ps1
./scripts/run_uvm.ps1 -TestName ALL -HighPerformance 1 -MetricsFile build/uvm_depth_metrics_hp.csv
python scripts/run_matrix.py
python scripts/run_axis_reset.py
python scripts/run_formal.py
python scripts/run_mutation.py
vivado -mode batch -source bench/vivado/check_cdc.tcl -tclargs route
python scripts/check_route.py
python bench/test_metrics.py
./scripts/run_benchmark.ps1
```

## References

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

## License

[MIT License](LICENSE)
