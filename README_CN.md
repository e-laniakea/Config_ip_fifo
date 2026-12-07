# Config_ip_fifo

[English](README.md) | [中文文档](README_CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![HDL: Verilog-2001 | SystemVerilog](https://img.shields.io/badge/HDL-Verilog--2001%20%7C%20SystemVerilog-0E7490.svg)](#目录结构)
[![Verification: UVM 1.2 (100% Cov)](https://img.shields.io/badge/Verification-UVM%201.2%20(100%25%20Cov)-16A34A.svg)](#验证结果总览)
[![FPGA: Artix-7 Synthesized](https://img.shields.io/badge/FPGA-Artix--7%20Synthesized-EA580C.svg)](#artix-7-ooc-综合对比xilinx-fifo-generator-v132)

一款纯 Verilog-2001 编写、无厂商绑定、全参数可配置的 **同步/异步 FIFO RTL IP**。架构严格遵循 Clifford E. Cummings 经典论文（SNUG 2002 Rev 1.2 / `cdc.pdf`）的格雷码 Style #2 跨时钟域设计，支持 FPGA Block RAM（`RAMB18E1`/`RAMB36E1`）与 Distributed LUT-RAM 精准推断、零气泡首字直通（FWFT）、双向非对称位宽转换（`1:1`、`1:2`、`2:1`、`1:4`、`4:1`、`1:8`、`8:1`）、带 `rst_busy` 安全门控的复位同步桥以及标准 AXI4-Stream 封装（`config_fifo_axis`）；配套完整分层 **UVM 1.2** 验证平台（覆盖 *FIFO Depth Calculation Made Easy* 全部经典深度场景）以及与 **Vivado 2022.2 Xilinx FIFO Generator v13.2** 的仿真及 Artix-7 综合实测对比。

---

## 核心特性

- **同步 / 异步一体化架构（`FIFO_ASYNC = 0 | 1`）**：
  - 异步模式采用 Cummings Style #2 双指针（Binary + Gray 并行更新）与可配置级数 `SYNC_STAGES ≥ 2` 的 CDC 同步器（标注 `ASYNC_REG = "TRUE"` 与 `SHREG_EXTRACT = "NO"`）。
  - 同步模式通过 `generate` 在综合阶段自动裁剪 CDC 同步链，实现零延迟指针交互。
- **真正推断 FPGA Block RAM 与 LUT-RAM（`MEM_TYPE = "AUTO" | "BRAM" | "LUTRAM"`）**：
  - 同步简单双口 RAM（`fifo_mem.v`）彻底修复了旧版异步组合读阻塞 BRAM 推断的缺陷，实测 `RAMB18E1` 用量与 Xilinx FIFO Generator 完全一致（`32×512` 仅占 `0.5` 块 BRAM，`32→256` 深度 `2048` 仅占 `4.0` 块 BRAM）。
- **Standard（1 周期读）与零气泡 FWFT（0 周期读）可选（`FWFT_MODE = 0 | 1`）**：
  - 2 级预取/滑槽适配器（`fifo_fwft_adapter.v`）在保留同步 BRAM 的同时实现 100% 满吞吐连续读取，且读侧数据计数严格守恒（`rd_data_count = core_rd_data_count + adapter_occ`）。
- **对称与非对称位宽转换（`1:1` 至 `1:8` / `8:1`）**：
  - 支持 `FIRST_WORD_MSB = 1`（与 Xilinx PG057 一致）与 `0`（LSB 优先）两种高低字打包顺序。
- **完备的工程状态标志与安全复位**：
  - 消除旧版 1 周期相位错位的精确 `wr_data_count` / `rd_data_count`、`almost_full` / `almost_empty`、可编程阈值 `prog_full` / `prog_empty`、`wr_ack`、`valid`、`overflow`、`underflow`，以及异步断言/同步释放复位桥（`wr_rst_busy` / `rd_rst_busy`）。
- **标准 AXI4-Stream CDC 封装（`config_fifo_axis.v`）**：
  - 原生支持 `s_axis_*` / `m_axis_*` 握手，打包透传 `{tuser, tlast, tkeep, tdata}`，任意上下游气泡与反压下零丢包。
- **精准 Vivado CDC 时序约束（`constraints/config_fifo_cdc.xdc`）**：
  - 对格雷码跨时钟域路径施加 `set_max_delay -datapath_only`（上限 `min(T_wclk, T_rclk)`），避免全局 `set_false_path` 带来的多 bit 偏斜隐患。

关于原 `C:\Xilinx\asyn_fifo\` 四个历史版本的缺陷审计以及重构后的模块微架构详解，请查阅 **[docs/ARCHITECTURE_CN.md](docs/ARCHITECTURE_CN.md)**（[English Version](docs/ARCHITECTURE.md)）。

---

## 目录结构

```text
Config_ip_fifo/
├── LICENSE                             # MIT 开源许可证
├── README.md                           # 英文说明文档
├── README_CN.md                        # 中文说明文档
├── rtl/
│   ├── config_fifo.v                   # 顶层可配置同步/异步 FIFO IP
│   ├── config_fifo_axis.v              # AXI4-Stream CDC/数据 FIFO 封装
│   ├── fifo_wptr_ctrl.v                # Cummings Style #2 写指针与标志控制器
│   ├── fifo_rptr_ctrl.v                # Cummings Style #2 读指针与标志控制器
│   ├── fifo_mem.v                      # 同步 SDP 非对称 BRAM / LUT-RAM 存储体
│   ├── fifo_fwft_adapter.v             # 零气泡 2 级预取/滑槽 FWFT 适配器
│   ├── fifo_cdc_sync.v                 # N 级 ASYNC_REG 格雷码 CDC 同步器
│   └── fifo_rst_sync.v                 # 异步断言/同步释放复位同步桥
├── constraints/
│   └── config_fifo_cdc.xdc             # 分域 Vivado set_max_delay CDC 约束
├── tb/
│   ├── uvm/
│   │   ├── fifo_if.sv                  # 动态时钟 SV 接口与协议断言
│   │   ├── fifo_uvm_pkg.sv             # UVM 1.2 Agent、计分板、覆盖率与 11 个测试类
│   │   └── uvm_tb_top.sv               # 参数化 UVM 顶层平台
│   └── sweep/
│       ├── sweep_tb.sv                 # 26 组参数矩阵全覆盖回归测试
│       └── axis_tb.sv                  # AXI4-Stream 随机气泡与反压测试
├── bench/
│   ├── vivado/
│   │   ├── xfifo_tb.sv                 # Xilinx FIFO Generator v13.2 PDF 深度用例测试平台
│   │   ├── xfifo_sim.tcl               # Vivado XSim 批处理仿真脚本
│   │   └── synth_compare.tcl           # Artix-7 OOC 综合对比脚本（5 组对齐配置）
│   └── compare.py                      # 报告解析、CSV 汇总与对比图表生成脚本
├── scripts/
│   ├── run_uvm.ps1                     # ModelSim UVM 1.2 回归脚本（17 个用例）
│   ├── run_sweep.ps1                   # 27 组配置矩阵 + AXI4-Stream 回归脚本
│   └── run_benchmark.ps1               # 一键运行 Xilinx 仿真/综合对比并重绘图表
├── results/
│   ├── depth_cases_metrics.csv         # PDF 深度用例行为对比数据（自研 vs Xilinx）
│   ├── hardware_metrics.csv            # Artix-7 OOC 资源与 Fmax 数据（自研 vs Xilinx）
│   └── sweep_summary.txt               # 27 组配置矩阵全部通过记录
└── docs/
    ├── ARCHITECTURE.md                 # 旧版审计与微架构说明（英文）
    ├── ARCHITECTURE_CN.md              # 旧版审计与微架构说明（中文）
    └── images/
        ├── depth_cases_comparison.png  # PDF 深度用例峰值占用与首字延迟对比图
        └── hardware_comparison.png     # Artix-7 OOC LUT/FF/BRAM/Fmax 对比图
```

---

## 参数与例化说明

### `config_fifo` 核心参数

| 参数名 | 默认值 | 说明 |
|---|---|---|
| `FIFO_ASYNC` | `1` | `1` = 双时钟异步模式（格雷码 CDC）；`0` = 单时钟同步模式（统一由 `wclk` 驱动） |
| `WRITE_WIDTH` | `32` | 写端口数据位宽（bit） |
| `READ_WIDTH` | `32` | 读端口数据位宽（bit，读写位宽比支持 `{1, 2, 4, 8}` 双向任意比例） |
| `WRITE_DEPTH` | `64` | 写侧深度（字数，组深度 `GROUP_DEPTH = WRITE_DEPTH / WRITE_RATIO` 需为 2 的幂且 `≥ 4`） |
| `FWFT_MODE` | `0` | `0` = Standard 标准模式（1 拍读延迟）；`1` = FWFT 首字直通模式（0 拍读延迟，含 `+2` 预取容量） |
| `SYNC_STAGES` | `2` | 格雷码与复位同步器触发器级数（`≥ 2`） |
| `PROG_FULL_THRESH` | `(WRITE_DEPTH × 3) / 4` | 可编程满标志阈值（写侧字数，`1 .. WRITE_DEPTH`） |
| `PROG_EMPTY_THRESH` | `READ_DEPTH / 4` | 可编程空标志阈值（读侧字数，`0 .. READ_DEPTH - 1`） |
| `MEM_TYPE` | `"AUTO"` | 存储类型：`"AUTO"`、`"BRAM"` 或 `"LUTRAM"` |
| `BRAM_THRESHOLD_BITS` | `4096` | `"AUTO"` 模式下自动切换为 BRAM 的总比特数阈值 |
| `FIRST_WORD_MSB` | `1` | 非对称打包顺序：`1` = 高位优先（对齐 Xilinx PG057），`0` = 低位优先 |
| `RESET_SYNC_EN` | `1` | `1` = 启用异步断言/同步释放复位同步器及 `wr_rst_busy` / `rd_rst_busy` 保护 |

### Verilog 例化示例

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

## 验证结果总览

### 1. UVM 1.2 验证套件（`17/17` 用例全通过，功能覆盖率 `100.00%`）
基于 ModelSim SE-64 10.5 运行（`.\scripts\run_uvm.ps1 -TestName ALL`）：
- **完整覆盖 `fifodepthcalculationmadeeasy2.pdf` 全部 8 组经典深度场景（Case 1–10）**：100% 比特精确比对，0 协议断言错误，0 溢出/下溢，0 满停顿。
- **全标志压测、溢出/下溢、指针回绕与中途复位恢复（`fifo_stress_flags_test`）**：同时验证 `FWFT_MODE = 1`（实测满容量 `32 + 2 = 34` 字）与 `FWFT_MODE = 0`（`32` 字），功能覆盖率达到 **`100.00%`**（`wr = 100%`、`rd = 100%`、`events = 100%`）。
- **非对称位宽测试（`fifo_asym_test`）**：覆盖 `32 → 256`（`D = 256`）与 `256 → 32`（`D = 32`）的 FWFT 与 Standard 模式，含全满写空读与 2 倍深度并发流式读写。
- **单时钟同步模式（`fifo_sync_test`）**：验证 `FIFO_ASYNC = 0` 在 FWFT 与 Standard 模式下的同时读写与满边界操作。

### 2. 参数矩阵与 AXI4-Stream 回归（`27/27` 配置全通过）
运行 `.\scripts\run_sweep.ps1`（详见 [results/sweep_summary.txt](results/sweep_summary.txt)）：
- **26 组 `config_fifo` 配置**：覆盖异步/同步、Standard/FWFT、BRAM/LUT-RAM、`SYNC_STAGES = 2 | 3`、`FIRST_WORD_MSB = 1 | 0` 及全部比例（`8→8`、`32→32`、`16→32`、`32→16`、`16→64`、`64→16`、`32→256`、`256→32`）。
- **`config_fifo_axis`**：200 拍随机上游气泡 + 下游反压测试，`{tuser, tlast, tkeep, tdata}` 逐拍无误。

---

## 与 Xilinx Vivado 2022.2 FIFO Generator v13.2 对比

### `fifodepthcalculationmadeeasy2.pdf` 行为仿真对比

在完全一致的时钟频率、相位偏移、突发长度与空闲周期条件下，分别对 `Config_ip_fifo`（UVM 1.2）和 Xilinx `fifo_generator` v13.2（`Independent_Clocks_Block_RAM`、`First_Word_Fall_Through`、`Enable_Safety_Circuit = true`，Vivado XSim）进行实测对比。完整数据见 [results/depth_cases_metrics.csv](results/depth_cases_metrics.csv)。

![PDF 深度用例行为对比图](docs/images/depth_cases_comparison.png)

| 场景（`fifodepthcalculationmadeeasy2.pdf`） | PDF 理论最小深度 | 测试深度 | `Config_ip_fifo` 峰值占用 | Xilinx FIFO 峰值占用 | `Config_ip_fifo` 首字延迟 (ns) | Xilinx FIFO 首字延迟 (ns) |
|---|---:|---:|---:|---:|---:|---:|
| Case 1（80 → 50 MHz，0/0 空闲，B=120） | 45 | 64 | **50** | 52 | **105.00** | 144.25 |
| Case 3（80 → 50 MHz，50%/25%，B=120） | 83 | 128 | **84** | 84 | **105.00** | 145.25 |
| Case 5（30 → 50 MHz，0/0 空闲，B=120） | 1 | 16 | **4** | 6 | **113.32** | 158.31 |
| Case 6（30 → 50 MHz，1/3 空闲，B=120） | 20 | 32 | **22** | 22 | **113.32** | 155.81 |
| Case 7（30 → 30 MHz，同频相移，B=120） | 1 | 16 | **7** | 8 | **200.00** | 245.04 |
| Case 8（50 → 50 MHz，1/3 空闲，B=120） | 60 | 64 | **62** | 62 | **120.00** | 146.30 |
| Case 9（100 MHz，B=160，8/10 读） | 32 | 64 | **37** | 38 | **60.00** | 73.70 |
| Case 10（25 → 100 MHz，25% 读窗，B=100） | 75 | 128 | **74** | 75 | **2950.00** | 2967.10 |

**行为对比结论**：
1. **首字 CDC 延迟降低 1~2 个读时钟周期**：在全部连续读场景（Case 1–9）中，`Config_ip_fifo` 的首字写到读延迟比 Xilinx `fifo_generator` v13.2 BRAM FWFT **低 18%~28%**（例如 Case 1：`105.0 ns` vs `144.3 ns`；Case 9：`60.0 ns` vs `73.7 ns`），峰值瞬时占用低 `1~2` 字。
2. **真实硬件 CDC 深度余量验证**：教材公式假设跨时钟域零延迟，实测表明两款 IP 的真实峰值占用均高于理论值（如 Case 1 为 `50`/`52` vs 理论 `45`，Case 5 为 `4`/`6` vs 理论 `1`），直接印证了为何异步流式 FIFO 深度建议取 `≥ 16`。

---

### Artix-7 OOC 综合对比（Xilinx FIFO Generator v13.2）

在 **Vivado 2022.2** 中面向 **Artix-7（`xc7a35tcpg236-1`）** 执行 Out-of-Context 综合，两端开启完全一致的功能标志（`almost_full/empty`、`prog_full/empty`、`data_count`、`valid`、`wr_ack`、`overflow`、`underflow` 及复位安全电路），所有时钟统一约束为 100 MHz（`10.0 ns`）。完整数据见 [results/hardware_metrics.csv](results/hardware_metrics.csv)。

![Artix-7 OOC 综合资源与主频对比图](docs/images/hardware_comparison.png)

| 配置 | IP 核 | Slice LUTs | Logic / Mem LUTs | Slice FFs | BRAM Tiles (RAMB18 等效) | WNS @ 100 MHz (ns) | 估算 Fmax (MHz) |
|---|---|---:|---|---:|---:|---:|---:|
| **A**：异步 BRAM Standard `32×512` | `Config_ip_fifo` | **89** | `89 / 0` | **112** | **0.5 (1)** | +4.084 | 169.03 |
| **A**：异步 BRAM Standard `32×512` | Xilinx FIFO Gen v13.2 | 142 | `139 / 3` | 217 | 0.5 (1) | +6.715 | **304.41** |
| **B**：异步 BRAM FWFT `32×512` | `Config_ip_fifo` | **128** | `128 / 0` | **176** | **0.5 (1)** | +4.408 | 178.83 |
| **B**：异步 BRAM FWFT `32×512` | Xilinx FIFO Gen v13.2 | 142 | `139 / 3` | 261 | 0.5 (1) | +6.614 | **295.33** |
| **C**：异步 LUTRAM FWFT `32×64` | `Config_ip_fifo` | 152 | `108 / 44` | **178** | **0.0 (0)** | +4.868 | 194.86 |
| **C**：异步 LUTRAM FWFT `32×64` | Xilinx FIFO Gen v13.2 | **143** | `99 / 44` | 220 | 0.0 (0) | +7.031 | **336.81** |
| **D**：异步 BRAM FWFT `32→256`（`D=2048`） | `Config_ip_fifo` | 361 | `361 / 0` | 620 | **4.0 (8)** | +4.378 | 177.87 |
| **D**：异步 BRAM FWFT `32→256`（`D=2048`） | Xilinx FIFO Gen v13.2 | **150** | `147 / 3` | **493** | 4.0 (8) | +6.614 | **295.33** |
| **E**：同步 BRAM FWFT `32×512` | `Config_ip_fifo` | 139 | `139 / 0` | **116** | **0.5 (1)** | +3.917 | 164.39 |
| **E**：同步 BRAM FWFT `32×512` | Xilinx FIFO Gen v13.2 | **92** | `92 / 0` | 134 | 0.5 (1) | +6.614 | **295.33** |

**硬件架构权衡分析**：
- **存储资源 100% 对齐**：5 组配置中，`Config_ip_fifo` 推断出的 BRAM（`1` / `8` 个 `RAMB18E1`）与分布式 RAM（`44` 个 LUTRAM）数量与 Xilinx 官方 IP **分毫不差**，且完全不依赖厂商加密网表，支持任意 FPGA/ASIC 移植。
- **对称异步 BRAM 逻辑开销大幅领先**：异步 BRAM Standard 模式下比 Xilinx **少用 37.3% LUT 与 48.4% FF**（`89 LUT / 112 FF` vs `142 LUT / 217 FF`）；异步 BRAM FWFT 模式下 **少用 9.9% LUT 与 32.6% FF**（`128 LUT / 176 FF` vs `142 LUT / 261 FF`）。
- **低延迟/同拍计数 vs 极致主频权衡**：`Config_ip_fifo` 在单周期内直接完成 `gray2bin` 与同拍对齐的 `wr_data_count`/`rd_data_count`/`prog_*` 标志计算（Artix-7 `-1` 综合后估算 Fmax 达 `164–195 MHz`，留有充足时序余量），换取更低的首字 CDC 延迟和零计数错位；Xilinx 官方 IP 通过在 `gray2bin` 与 `RAMB18E1` 内部 `DOA_REG` 插入额外流水级（将 256-bit 宽口 FWFT 输出寄存吸收进 BRAM 内部），获得更高综合 Fmax（`295–337 MHz`）与宽口 LUT 优势，代价是首字延迟多 `1~2` 周期、对称模式 FF 开销更高且绑定 Xilinx 器件原语。

---

## 快速复现（PowerShell）

在安装了 ModelSim SE-64 10.5、Vivado 2022.2 与 Python 3.10（`numpy`、`matplotlib`）的 Windows 环境中：

```powershell
# 1. 运行全套 UVM 1.2 验证（17 个用例，100% 功能覆盖率）
.\scripts\run_uvm.ps1 -TestName ALL

# 2. 运行 26 组参数矩阵 + AXI4-Stream 回归测试（共 27 组配置）
.\scripts\run_sweep.ps1

# 3. 一键运行 Xilinx FIFO Generator v13.2 XSim 仿真 + Artix-7 OOC 综合并重新生成对比图
.\scripts\run_benchmark.ps1
```

---

## 开源许可

本项目采用 **[MIT License](LICENSE)** 开源协议，可自由用于商业与非商业项目。
