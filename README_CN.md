# Config_ip_fifo

[English](README.md) · [中文](README_CN.md) · [MIT](LICENSE)

## Vivado 2022.2 开发板示例

[打开 fifo_demo.xpr](demo/prj/fifo_demo.xpr) · [工程与引脚说明](demo/README.md) · [分组实测](demo/measurements/groups.csv) · [逐项结果](demo/measurements/comparison.csv)

完整克隆仓库后，用 Vivado 打开 `demo/prj/fifo_demo.xpr`。目标为达芬奇 Pro A7-A 35T（`xc7a35tfgg484-2`），板载时钟 50 MHz。也可从 `demo` 目录执行 `vivado -mode batch -source build.tcl` 重建。运行 `python -B demo/sim/check.py` 可在本仓库根目录检查基础工程的后端逻辑。

11 个回归位流，原 293 项和 2,804 个新步骤均匹配。新增 AXI4-Stream 测试在 8 个配置中并行核对 BRAM 与 LUTRAM。门控时钟回放不测量亚稳态概率。 [回归命令与依赖](demo/STANDALONE.md)

## 第四版 · Artix-7 验证

2026-12-12 使用 11 个新镜像上板。[原 293 项和新增 2,804 步](demo/rev4/README_CN.md)均与仿真参考匹配，原始用例和新增步骤分别统计。[硬件记录索引](results/rev4/board.csv)含 39,866 次请求与响应的文件指纹。

[改动、接入和复现](demo/rev4/README_CN.md) · [ModelSim 参考向量](results/rev4/uvm.json) · [35T 时序](demo/measurements/timing.txt) · [35T 设计规则检查](demo/measurements/drc.txt) · [非对称 BRAM 独立实现](results/rev4/ooc/summary.txt)

第四版修复了 AXIS 首拍受阻时 S 端独立复位造成的高性能读计数错误。BRAM 地址和写通道选择采用同步寄存器。写请求需来自同步逻辑，写时钟的上升沿和下降沿均须进行时序分析。关闭复位桥时，外部联合复位需覆盖两个时钟域各自的上升沿，再按本域时钟同步释放。下方历史基准表和旧镜像保留当时的构建结果，源码指纹与第四版不同。

可综合的 Verilog-2001 同步和异步 FIFO。`config_fifo` 提供 Standard 和 FWFT 两种读模式，支持双向 1、2、4、8 倍位宽变换。`config_fifo_axis` 支持数据、字节选通、帧尾和用户标记。两个顶层沿用原端口及原参数顺序。

## 接入时的三个选择

1. **复位范围。** AXIS 上电时请同时复位 S 和 M。运行中单独复位 S 会清空队列及尚未呈现的预取数据。M 端已经给出且受阻的一拍保持有效，直到成功交付一次或 M 也复位。整包作废时，请复位 M 和下游。单独复位 M 也会清空内部 FIFO。
2. **状态延迟。** 末尾参数 `HIGH_PERFORMANCE` 默认为 0。设为 1 后，计数、almost 和 prog 水位在各自时钟域延后一拍。满、空、写应答、读有效和数据时序保持不变。满写和空读保护继续使用即时标志。若依赖水位节流，请给新增的一拍预留余量。
3. **容量。** `WRITE_DEPTH` 按写字计。Standard 读请求成功后下一拍返回。FWFT 的当前字在有效时可直接取走。等宽 FWFT 与 AXIS 的两个读槽允许总容量达到 `DEPTH+2`。写端计数只反映 RAM 占用，读端计数包含读槽。异步时两端视图受同步延迟影响。

详见[架构及跨域集成说明](docs/ARCHITECTURE_CN.md)。AXIS 数据宽度为整字节，`USER_WIDTH` 至少为 1。同步模式所有寄存器使用 `s_axis_aclk`。

## 原生参数与例化

| 参数 | 默认值 | 说明 |
|---|---|---|
| `FIFO_ASYNC` | `1` | 1 双时钟，0 仅使用 wclk 和 wrst_n |
| `WRITE_WIDTH / READ_WIDTH` | `32 / 32` | 读写总位数相等，比例限定如上 |
| `WRITE_DEPTH` | `64` | 按较宽字折算的组深度是 2 的幂且至少为 4 |
| `FWFT_MODE` | `0` | 0 Standard，1 FWFT |
| `SYNC_STAGES` | `2` | 复位与指针同步级数，至少为 2 |
| `PROG_FULL_THRESH` | `3*WRITE_DEPTH/4` | 1 至 WRITE_DEPTH |
| `PROG_EMPTY_THRESH` | `READ_DEPTH/4` | 0 至 READ_DEPTH−1 |
| `MEM_TYPE` | `AUTO` | AUTO、BRAM 或 LUTRAM |
| `BRAM_THRESHOLD_BITS` | `4096` | AUTO 在此容量及以上选择 BRAM |
| `FIRST_WORD_MSB` | `1` | 1 高位优先，0 低位优先 |
| `RESET_SYNC_EN` | `1` | 设为 0 时须由外部协调双域清空和各自同步释放 |
| `HIGH_PERFORMANCE` | `0` | 1 仅流水化状态统计，AXIS 也支持 |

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

## 验证结果

- [UVM 1.2](results/uvm_summary.txt) 在 ModelSim SE-64 10.5 上两种状态模式各通过 17 项。读写覆盖分别按各时钟域的真实成交事件统计。异步压力测试的读、写标志覆盖均为 100%，事件覆盖 75%，均值 91.67%。时钟相位错开，未发生同一时刻成交。同步用例覆盖了同时成交。
- [ModelSim 扫描](results/sweep_summary.txt) 通过 26 种原生配置和 AXIS 用例。[Icarus 矩阵](results/matrix_summary.txt) 通过 224 组，并穷举一位 FWFT 适配器的 28 个可达状态。[独立复位](results/axis_reset_summary.txt) 8 组均通过。
- [Yosys 时序归纳](results/formal_summary.txt) 允许任意双时钟交错，覆盖 Standard 和 FWFT 的 Gray 指针、顺序和读写安全。证明限定深度 4、等宽 1 位、两级同步、LUTRAM、默认状态延迟，旁路复位桥并假设共同复位。[变异测试](results/mutation_summary.txt) 检出 15/15 个故意引入的错误。

## 时钟与复位

建立时钟后在异步 FIFO 实例内执行 `source constraints/config_fifo_cdc.tcl`。每方向的 Gray 总线同时施加最大数据路径延迟和偏斜上限。AXIS 另有 M 复位桥，顶层约束示例见 [check_cdc.tcl](bench/vivado/check_cdc.tcl)。

下表为 Vivado 2022.2、Artix-7 `xc7a35tcpg236-1` 的[独立布局布线](results/route_metrics.csv)。写周期 10 ns，读周期 7 ns，偏斜限值 7 ns，单位均为 ns。

| 顶层与深度 | 每方向位数 | 写至读偏斜 | 读至写偏斜 | WNS | WHS |
|---|---:|---:|---:|---:|---:|
| config_fifo_64 | 7 | 1.028 | 1.174 | 1.857 | 0.096 |
| config_fifo_axis_64 | 7 | 0.655 | 0.750 | 2.858 | 0.108 |
| config_fifo_axis_512 | 10 | 0.894 | 1.279 | 2.216 | 0.090 |

每组仍有 2 条 CDC-6 多位同步告警。两个深度 64 的 LUTRAM 配置还有 32 和 38 条 CDC-15 读使能跨域告警。已核对[端点数量和约束](results/cdc_summary.txt)。集成后仍需检查实际时钟源、引脚、复位最小脉宽、跨复位域时序和 RAM 读写互斥。独立工程使用示例时钟位置，未提供板级端口位置或外部延迟。

## 深度与资源实测

[8 组深度场景](results/depth_cases_metrics.csv)均使用异步 32 位 BRAM FWFT。自研核和 Xilinx FIFO Generator v13.2 分别使用 ModelSim 与 XSim。首字延迟从首写成交计至首次读出，包含时钟相位和读请求调度。Case 10 特意推迟 300 个读时钟。表中成对数据顺序为自研核 / Xilinx。

| 用例 | 配置深度 | 峰值占用 | 首字延迟 ns | 每侧成交数 |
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

[100 MHz 独立综合](results/hardware_metrics.csv)比较 5 组配置。下表顺序为默认 / 流水 / Xilinx。异步配置的状态流水改善了估算主频，同步例略降。主频由 10 ns 约束下的 WNS 推算，实际工作频率需按目标工程布线结果确定。

| 配置 | LUT | FF | 估算 MHz |
|---|---:|---:|---:|
| async_bram_std_32x512 | 89 / 99 / 142 | 112 / 132 / 217 | 169.03 / 230.95 / 304.41 |
| async_bram_fwft_32x512 | 128 / 132 / 142 | 176 / 198 / 261 | 178.83 / 217.82 / 295.33 |
| async_lutram_fwft_32x64 | 152 / 152 / 143 | 178 / 194 / 220 | 194.86 / 245.64 / 336.81 |
| async_asym_32to256_bram_fwft | 361 / 369 / 150 | 620 / 643 / 493 | 177.87 / 223.76 / 295.33 |
| sync_bram_fwft_32x512 | 139 / 107 / 92 | 116 / 108 / 134 | 164.39 / 163.83 / 295.33 |

![Artix-7](docs/images/hardware_comparison.png)

## 复现步骤

在仓库根目录使用 PowerShell、ModelSim SE-64、64 位 GCC、Icarus、Vivado 2022.2、Python 3.10、NumPy、Matplotlib 及 Yosys 或 yowasp-yosys。默认基准会重跑仿真和综合。使用 `-SkipSim` 或 `-SkipSynth` 复用结果时，脚本会核对输入源文件和产物指纹。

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

## 参考资料

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.

## 开源许可

[MIT License](LICENSE)
