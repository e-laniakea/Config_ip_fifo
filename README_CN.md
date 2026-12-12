# Config_ip_fifo

[English](README.md) · [中文](README_CN.md) · [MIT](LICENSE)

可综合 Verilog-2001 编写的同步/异步 FIFO（`config_fifo`）与 AXI4-Stream 封装（`config_fifo_axis`）。支持 Standard（1 拍读）和 FWFT（0 拍首字直通）输出、双向 `1:2` / `1:4` / `1:8` 位宽变换、BRAM / LUTRAM 存储推断、可选单拍状态流水（`HIGH_PERFORMANCE`），并提供 Vivado 2022.2 Artix-7 35T 实板工程（[`demo/`](demo/README.md)）。

## 使用说明与参数

- `FIFO_ASYNC=1` 采用格雷码 CDC 指针与双域复位桥；`FIFO_ASYNC=0` 统一工作在 `wclk`（AXIS 模式为 `s_axis_aclk`）。AXIS 上电需同时复位 S/M 两侧，运行中单独拉低 `s_axis_aresetn` 或 `m_axis_aresetn` 均可清空排队数据。
- `FWFT_MODE=1` 在读侧增加两级预取槽位（等宽 FWFT/AXIS 总容量可达 `DEPTH+2`，`rd_data_count` 统计包含读槽）。
- `HIGH_PERFORMANCE=1` 将计数及 `almost`/`prog` 阈值打一拍以提升时序，同时保持 `full`、`empty`、`valid` 和读写数据延迟不变。

跨时钟约束与非对称打包说明见 [`docs/ARCHITECTURE_CN.md`](docs/ARCHITECTURE_CN.md)。

| 参数 | 默认值 | 说明 |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1`：双时钟异步（格雷码 CDC）；`0`：单时钟同步（`wclk` / `wrst_n`） |
| `WRITE_WIDTH` / `READ_WIDTH` | `32` / `32` | 读写总位数一致，比例 `{1, 2, 4, 8}`（AXIS `DATA_WIDTH` 须为 8 的倍数） |
| `WRITE_DEPTH` | `64` | 组深度（`WRITE_DEPTH / WRITE_RATIO`）为 2 的幂且 `>= 4` |
| `FWFT_MODE` | `0` | `0`：Standard（1 拍延迟）；`1`：FWFT（0 拍延迟） |
| `SYNC_STAGES` | `2` | CDC 与复位同步级数（`>= 2`） |
| `PROG_FULL_THRESH` | `3*WRITE_DEPTH/4` | `1 .. WRITE_DEPTH` |
| `PROG_EMPTY_THRESH` | `READ_DEPTH/4` | `0 .. READ_DEPTH-1` |
| `MEM_TYPE` | `AUTO` | `AUTO`、`BRAM` 或 `LUTRAM` |
| `BRAM_THRESHOLD_BITS` | `4096` | `AUTO` 容量达到该阈值及以上时选用 BRAM |
| `FIRST_WORD_MSB` | `1` | `1`：高位通道优先，`0`：低位优先 |
| `RESET_SYNC_EN` | `1` | `1`：内置复位桥；`0`：需外部协调双域复位并各自同步释放 |
| `HIGH_PERFORMANCE` | `0` | `1`：仅状态计数与 `almost`/`prog` 标志打一拍（AXIS 同样支持） |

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

## CDC 约束与布局布线结果

定义时钟后在异步 FIFO 实例内执行 `source constraints/config_fifo_cdc.tcl`，为双向格雷码总线施加 `set_max_delay -datapath_only` 与 `set_bus_skew`（AXIS 顶层示例见 [`bench/vivado/check_cdc.tcl`](bench/vivado/check_cdc.tcl)）。以下为 Vivado 2022.2、Artix-7 `xc7a35tcpg236-1`（`wclk=10 ns`、`rclk=7 ns`、偏斜上限 `7 ns`）布局布线实测（[`results/route_metrics.csv`](results/route_metrics.csv)，[`results/cdc_summary.txt`](results/cdc_summary.txt)）：

| 顶层与深度 | 每方向位数 | 写至读偏斜 | 读至写偏斜 | WNS (ns) | WHS (ns) |
|---|---:|---:|---:|---:|---:|
| `config_fifo_64` | 7 | 1.028 ns | 1.174 ns | +1.857 | +0.096 |
| `config_fifo_axis_64` | 7 | 0.655 ns | 0.750 ns | +2.858 | +0.108 |
| `config_fifo_axis_512` | 10 | 0.894 ns | 1.279 ns | +2.216 | +0.090 |

## Vivado 2022.2 实板示例

打开 [`demo/prj/fifo_demo.xpr`](demo/prj/fifo_demo.xpr) 可直接用于达芬奇 Pro A7-A 35T（`xc7a35tfgg484-2`，PLL 产生 50/75/100 MHz 时钟），也可在 `demo/` 目录执行 `vivado -mode batch -source build.tcl` 重建，或运行 `python -B demo/sim/check.py` 做本地验证。11 组回归位流全部通过 293 项原用例与 2,804 步扩展激励（共 39,866 次交互，8 组 AXIS 配置对比 BRAM 与 LUTRAM）。

详见 [demo/README.md](demo/README.md)、[demo/STANDALONE.md](demo/STANDALONE.md)、[demo/rev4/README_CN.md](demo/rev4/README_CN.md)、[results/rev4/board.csv](results/rev4/board.csv) 与 [demo/measurements/groups.csv](demo/measurements/groups.csv)。

## 与 Xilinx FIFO Generator v13.2 对比

32 位异步 BRAM FWFT 深度测试（[`results/depth_cases_metrics.csv`](results/depth_cases_metrics.csv)）在 ModelSim 与 Vivado XSim 中对比运行（Case 10 延迟 300 拍启动读取，成对列为 `本 IP / Xilinx`）：

| 用例 [3] | 配置深度 | 峰值占用 | 首字延迟 (ns) | 每侧成交数 |
|---|---:|---:|---:|---:|
| `Case1_80to50MHz_NoIdle` | 64 | 50 / 52 | 104.250 / 144.250 | 120 |
| `Case3_80to50MHz_Duty50_25` | 128 | 84 / 84 | 105.250 / 145.250 | 120 |
| `Case5_30to50MHz_NoIdle` | 16 | 4 / 6 | 111.657 / 158.313 | 120 |
| `Case6_30to50MHz_Idle1_3` | 32 | 22 / 22 | 109.157 / 155.813 | 120 |
| `Case7_30to30MHz_PhaseShift` | 16 | 6 / 8 | 178.370 / 245.038 | 120 |
| `Case8_50to50MHz_Idle1_3` | 64 | 61 / 62 | 106.300 / 146.300 | 120 |
| `Case9_100MHz_Burst160_8of10` | 64 | 36 / 38 | 53.700 / 73.700 | 160 |
| `Case10_25to100MHz_25pctWin` | 128 | 75 / 75 | 2987.100 / 2967.100 | 100 |

![FWFT 深度对比](docs/images/depth_cases_comparison.png)

Vivado 2022.2 `xc7a35tcpg236-1` 100 MHz OOC 综合数据（[`results/hardware_metrics.csv`](results/hardware_metrics.csv)，成对列为 `默认 / 流水(HIGH_PERFORMANCE=1) / Xilinx`）：

| 配置 | LUTs | FFs | 估算主频 (MHz) |
|---|---:|---:|---:|
| `async_bram_std_32x512` | 89 / 99 / 142 | 112 / 132 / 217 | 169.03 / 230.95 / 304.41 |
| `async_bram_fwft_32x512` | 128 / 132 / 142 | 176 / 198 / 261 | 178.83 / 217.82 / 295.33 |
| `async_lutram_fwft_32x64` | 152 / 152 / 143 | 178 / 194 / 220 | 194.86 / 245.64 / 336.81 |
| `async_asym_32to256_bram_fwft` | 361 / 369 / 150 | 620 / 643 / 493 | 177.87 / 223.76 / 295.33 |
| `sync_bram_fwft_32x512` | 139 / 107 / 92 | 116 / 108 / 134 | 164.39 / 163.83 / 295.33 |

![Artix-7 综合资源与主频对比](docs/images/hardware_comparison.png)

## 仿真验证与复现步骤

- ModelSim SE-64 10.5 UVM 1.2（[`results/uvm_summary.txt`](results/uvm_summary.txt)）：`HIGH_PERFORMANCE=0` 与 `1` 下均通过 17 项测试（读写标志覆盖 100%，压力测试总覆盖率 91.67%）。
- 参数矩阵与复位测试：ModelSim 26 组 + AXIS 全通（[`results/sweep_summary.txt`](results/sweep_summary.txt)）、Icarus 224 组配置通过（[`results/matrix_summary.txt`](results/matrix_summary.txt)）、8 组独立复位测试通过（[`results/axis_reset_summary.txt`](results/axis_reset_summary.txt)）。
- 形式验证与变异测试：Yosys 时序归纳证明（[`results/formal_summary.txt`](results/formal_summary.txt)）与 15/15 变异检出测试（[`results/mutation_summary.txt`](results/mutation_summary.txt)）通过。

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

## 参考资料与开源许可

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

本项目采用 [MIT License](LICENSE) 开源协议。
