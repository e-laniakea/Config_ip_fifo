# Config_ip_fifo

[English](README.md) | [中文文档](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![HDL: Verilog-2001](https://img.shields.io/badge/HDL-Verilog--2001-0E7490.svg)](#目录结构)
[![UVM 1.2](https://img.shields.io/badge/UVM%201.2-17%2F17%20Pass%20(100%25%20Cov)-16A34A.svg)](#功能验证)
[![Artix-7](https://img.shields.io/badge/Vivado-Artix--7%20Synthesized-EA580C.svg)](#与-xilinx-fifo-generator-v132-对比)

纯 Verilog-2001 编写的可配置同步/异步 FIFO IP，自带 AXI4-Stream 封装、Vivado 分域 CDC 约束脚本、UVM 1.2 验证平台，以及在 Artix-7 上与 Xilinx `fifo_generator` v13.2 的仿真和综合对比。

## 主要特性

- 支持异步双时钟（格雷码 Style #2 [1]）和单时钟同步模式（`FIFO_ASYNC = 0 | 1`）
- 自动或手动推断 Block RAM（`RAMB18E1`/`RAMB36E1`）和分布式 LUT-RAM（`MEM_TYPE = "AUTO" | "BRAM" | "LUTRAM"`）
- 支持 Standard（1 拍读）和零气泡 FWFT（0 拍读）两种输出模式（`FWFT_MODE = 0 | 1`）
- 支持对称与非对称位宽转换（`1:1`、`1:2`、`2:1`、`1:4`、`4:1`、`1:8`、`8:1`），支持 MSB/LSB 拼包顺序切换
- 完整的状态与安全信号：`full`、`almost_full`、`prog_full`、`wr_ack`、`overflow`、`empty`、`almost_empty`、`prog_empty`、`valid`、`underflow`、同拍对齐的 `wr_data_count`/`rd_data_count`，以及带 `wr_rst_busy`/`rd_rst_busy` 门控的复位同步桥 [2]
- 自带 AXI4-Stream 封装（`config_fifo_axis.v`）和 Vivado CDC 约束脚本（`set_max_delay -datapath_only`）

模块架构细节和边界处理说明见 [docs/ARCHITECTURE_CN.md](docs/ARCHITECTURE_CN.md)。

## 快速运行

环境要求：Windows PowerShell + ModelSim SE-64 + Vivado 2022.2 + Python 3（`numpy`、`matplotlib`）。

```powershell
.\scripts\run_uvm.ps1 -TestName ALL                          # 运行 17 个 UVM 1.2 用例
.\scripts\run_sweep.ps1                                      # 运行 27 组参数扫描 + AXI4-Stream 回归
vivado -mode batch -source bench\vivado\check_cdc.tcl        # 检查独立及嵌套实例的 Vivado CDC 约束
.\scripts\run_benchmark.ps1                                  # 运行 Xilinx XSim 仿真 + Artix-7 综合并重绘图
```

## 参数与例化

| 参数 | 默认值 | 说明 |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1`：双时钟异步（格雷码 CDC）；`0`：单时钟同步（统一用 `wclk`） |
| `WRITE_WIDTH` / `READ_WIDTH` | `32` / `32` | 读写位宽，双向比例支持 `{1, 2, 4, 8}` |
| `WRITE_DEPTH` | `64` | 写侧深度（`WRITE_DEPTH / WRITE_RATIO` 须为 2 的幂且 `≥ 4`） |
| `FWFT_MODE` | `0` | `0`：Standard（1 拍延迟）；`1`：FWFT（0 拍延迟，含 `+2` 预取容量） |
| `SYNC_STAGES` | `2` | CDC 与复位同步级数（`≥ 2`，标注 `ASYNC_REG = "TRUE"`） |
| `PROG_FULL_THRESH` | `(WRITE_DEPTH × 3) / 4` | 可编程满阈值（`1 .. WRITE_DEPTH`） |
| `PROG_EMPTY_THRESH` | `READ_DEPTH / 4` | 可编程空阈值（`0 .. READ_DEPTH - 1`） |
| `MEM_TYPE` | `"AUTO"` | `"AUTO"`（总容量 `≥ BRAM_THRESHOLD_BITS` 选 BRAM）、`"BRAM"` 或 `"LUTRAM"` |
| `FIRST_WORD_MSB` | `1` | 非对称打包顺序（`1`：高位优先 [4]，`0`：低位优先） |
| `RESET_SYNC_EN` | `1` | `1`：异步断言/同步释放复位桥 + `*_rst_busy` 保护 |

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

## 集成注意事项

- **复位开关（`RESET_SYNC_EN`）**：建议保持默认值 `1`。如果改成 `0` 关掉内部复位同步，外部逻辑必须同时拉低两个时钟域的复位、各自在本地时钟域同步释放，并且在复位期间停掉所有读写；不要只复位一侧就接着读写原来的队列。
- **FWFT 模式的读写计数**：开启 `FWFT_MODE = 1` 时，下游就算停着不读，预取适配器里也能先缓存 2 个字，同时写侧可以把腾出来的 RAM 空位继续写满。因此 `full` 和 `wr_data_count` 反映的是写侧 RAM 里的占用，而 `rd_data_count` 会把预取缓存里的字也算进去（跨时钟域计数本身还有同步延迟）。
- **AXI4-Stream 封装（`config_fifo_axis`）**：`DATA_WIDTH` 必须是 8 的整数倍（`≥ 8`），`USER_WIDTH ≥ 1`。由于位宽合法性检查只写在仿真初始化块里，综合前务必先核对例化参数。
- **Vivado CDC 约束（`constraints/config_fifo_cdc.tcl`）**：只在异步 FIFO 实例、且两侧时钟定义好之后，用 `source` 执行该 Tcl 脚本（不要直接用 `read_xdc`）：
  - 独立 OOC 综合：`source constraints/config_fifo_cdc.tcl`
  - 挂在上层模块里（比如 `config_fifo_axis`）：先 `current_instance u_fifo` → `source constraints/config_fifo_cdc.tcl` → 最后用不带参数的 `current_instance` 切回顶层；有多个异步例化就分别执行一次。
  - 加载时确认 `w2r` 和 `r2w` 两个方向都打印出了非零位数，并确保后续约束不要用 `set_clock_groups` 或大范围 `set_false_path` 覆盖它们。如果从旧工程升级，记得删掉原来的 `.xdc` 文件。

## 目录结构

```text
Config_ip_fifo/
├── rtl/                 # config_fifo、config_fifo_axis、指针控制、SDP RAM、FWFT、CDC/复位同步
├── constraints/         # Vivado CDC 时序约束脚本（config_fifo_cdc.tcl）
├── tb/
│   ├── uvm/             # UVM 1.2 环境、计分板、覆盖率与深度/压测用例
│   └── sweep/           # 26 组参数矩阵回归 + AXI4-Stream 测试
├── bench/               # Xilinx XSim、check_cdc.tcl、Artix-7 OOC 综合脚本 + 绘图脚本
├── scripts/             # PowerShell 运行脚本（run_uvm.ps1 / run_sweep.ps1 / run_benchmark.ps1）
├── results/             # 原始 CSV 数据与回归日志
└── docs/                # 中英文架构文档与对比图
```

## 功能验证

- **UVM 1.2（ModelSim SE-64 10.5）**：`17/17` 用例通过，0 断言报错。`fifo_stress_flags_test` 功能覆盖率 `100.00%`（覆盖满空/几乎满空/可编程阈值、溢出/下溢、4 倍回绕及中途复位恢复），同时覆盖文献 [3] 全部深度用例、`32↔256` 非对称位宽与同步模式。
- **参数矩阵回归**：`27/27` 通过（26 组 `config_fifo` 参数组合覆盖异步/同步、Standard/FWFT、BRAM/LUTRAM、比例 `1:1..1:8`/`8:1`、`SYNC_STAGES = 2|3`、`MSB = 1|0`，加 `config_fifo_axis` 随机气泡反压测试）。日志见 [results/sweep_summary.txt](results/sweep_summary.txt)。
- **Vivado CDC 约束校验**：运行 `vivado -mode batch -source bench/vivado/check_cdc.tcl`，验证独立和嵌套实例中两个方向都精确约束到 Gray 指针路径且无漏网跨时钟路径。

## 与 Xilinx FIFO Generator v13.2 对比

### 1. 行为仿真对比（经典深度用例 [3]，异步 BRAM FWFT）

相同频率、相位、突发长度与空闲周期下分别跑完两款 IP（`Config_ip_fifo` 用 ModelSim UVM，Xilinx `fifo_generator` v13.2 开启 `Enable_Safety_Circuit` 用 Vivado XSim）。原始数据见 [results/depth_cases_metrics.csv](results/depth_cases_metrics.csv)。

![PDF 深度用例行为对比](docs/images/depth_cases_comparison.png)

| 用例 [3] | 公式最小深度 | 测试深度 | `Config_ip_fifo` 峰值 | Xilinx 峰值 | `Config_ip_fifo` 首字延迟 (ns) | Xilinx 首字延迟 (ns) |
|---|---:|---:|---:|---:|---:|---:|
| Case 1（80→50 MHz，0/0 空闲，B=120） | 45 | 64 | **50** | 52 | **105.00** | 144.25 |
| Case 3（80→50 MHz，50%/25%，B=120） | 83 | 128 | **84** | 84 | **105.00** | 145.25 |
| Case 5（30→50 MHz，0/0 空闲，B=120） | 1 | 16 | **4** | 6 | **113.32** | 158.31 |
| Case 6（30→50 MHz，1/3 空闲，B=120） | 20 | 32 | **22** | 22 | **113.32** | 155.81 |
| Case 7（30→30 MHz，相移，B=120） | 1 | 16 | **7** | 8 | **200.00** | 245.04 |
| Case 8（50→50 MHz，1/3 空闲，B=120） | 60 | 64 | **62** | 62 | **120.00** | 146.30 |
| Case 9（100 MHz，B=160，8/10 读） | 32 | 64 | **37** | 38 | **60.00** | 73.70 |
| Case 10（25→100 MHz，25% 读窗，B=100） | 75 | 128 | **74** | 75 | **2950.00** | 2967.10 |

- Case 1–9 中 `Config_ip_fifo` 首字写到读 CDC 延迟少 1~2 个 `rclk` 周期（低 18%~28%），峰值占用低 1~2 字。
- 由于 CDC 往返同步延迟（`T_w2r + T_r2w`），两款 IP 在连续流式场景下的真实峰值都高于理想公式值，即便 `f_rclk ≥ f_wclk` 异步深度也建议 `≥ 16`。

### 2. Artix-7 OOC 综合对比（Vivado 2022.2，`xc7a35tcpg236-1`，100 MHz）

两边开启一致的标志位（`almost_*`、`prog_*`、`data_count`、`valid`、`wr_ack`、`overflow`、`underflow` 及复位安全电路）。原始数据见 [results/hardware_metrics.csv](results/hardware_metrics.csv)。

![Artix-7 OOC 综合对比](docs/images/hardware_comparison.png)

| 配置 | IP 核 | LUTs (逻辑/存储) | FFs | BRAM Tiles (R18 等效) | WNS (ns) | 估算 Fmax (MHz) |
|---|---|---:|---:|---:|---:|---:|
| **A**：异步 BRAM Std `32×512` | `Config_ip_fifo` | **89** (89/0) | **112** | **0.5 (1)** | +4.084 | 169.03 |
| **A**：异步 BRAM Std `32×512` | Xilinx v13.2 | 142 (139/3) | 217 | 0.5 (1) | +6.715 | **304.41** |
| **B**：异步 BRAM FWFT `32×512` | `Config_ip_fifo` | **128** (128/0) | **176** | **0.5 (1)** | +4.408 | 178.83 |
| **B**：异步 BRAM FWFT `32×512` | Xilinx v13.2 | 142 (139/3) | 261 | 0.5 (1) | +6.614 | **295.33** |
| **C**：异步 LUTRAM FWFT `32×64` | `Config_ip_fifo` | 152 (108/44) | **178** | **0.0 (0)** | +4.868 | 194.86 |
| **C**：异步 LUTRAM FWFT `32×64` | Xilinx v13.2 | **143** (99/44) | 220 | 0.0 (0) | +7.031 | **336.81** |
| **D**：异步 BRAM FWFT `32→256` (`D=2048`) | `Config_ip_fifo` | 361 (361/0) | 620 | **4.0 (8)** | +4.378 | 177.87 |
| **D**：异步 BRAM FWFT `32→256` (`D=2048`) | Xilinx v13.2 | **150** (147/3) | **493** | 4.0 (8) | +6.614 | **295.33** |
| **E**：同步 BRAM FWFT `32×512` | `Config_ip_fifo` | 139 (139/0) | **116** | **0.5 (1)** | +3.917 | 164.39 |
| **E**：同步 BRAM FWFT `32×512` | Xilinx v13.2 | **92** (92/0) | 134 | 0.5 (1) | +6.614 | **295.33** |

- **存储资源**：5 组配置的 BRAM（`1` / `8` 个 `RAMB18E1`）和 LUT-RAM（`44`）占用与 Xilinx 官方 IP 完全一致，且纯 RTL 不绑定器件原语。
- **逻辑资源**：对称异步 BRAM 场景下，Standard 模式少用 37% LUT / 48% FF，FWFT 模式少用 10% LUT / 33% FF。
- **取舍**：`Config_ip_fifo` 单拍计算同拍对齐的计数与标志，综合后估算主频 `164–195 MHz`（配置 D 因 256-bit FWFT 滑槽多出选择逻辑）；Xilinx 通过对 `gray2bin` 打拍并将输出寄存吸收进 BRAM 硬 `DOA_REG`，实现 `295–337 MHz`，代价是首字多 1~2 拍延迟且依赖 Xilinx 原语。

## 参考资料

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

## 开源许可

[MIT License](LICENSE)
