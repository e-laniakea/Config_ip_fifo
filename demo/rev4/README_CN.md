# 第四版 FIFO 回归

仓库提供[实测明细](../measurements/comparison.csv)和[位流摘要](../measurements/images.csv)。本地编译和下载后可用[独立脚本](../STANDALONE.md)复核本机采集的串口记录。

[English](README.md) · [IP 接入](../../README_CN.md) · [原始失败](../measurements/baseline_failure.txt) · [UVM 结果](../../results/rev4/uvm.json)

## 2026-12-12 实板结果

在 DaVinci Pro A7-A、XC7A35T、COM8 上串行下载并检查 11 个新镜像。[硬件记录索引](../../results/rev4/board.csv)列出每个镜像的日志目录、位流与报文 SHA-256。独立脱机复核覆盖 39,866 次请求和响应。其中 44 次故意破坏请求 CRC，板端均按预期拒绝，暂存寄存器没有被改写。

| 实测范围 | 对齐结果 |
|---|---:|
| [原 UVM 的板端重放](../../results/rev4/board.csv) | 34 / 34 |
| [原参数扫描与 AXIS 复位](../../results/rev4/board.csv) | 35 / 35 |
| 原最小深度矩阵的同步和异步配置 | 112 / 112 + 112 / 112 |
| 原用例合计，按组名和编号去重 | **293 / 293** |
| [新 UVM 的八个配置](../../results/rev4/board.csv)，每步分别读回 BRAM 和 LUTRAM | **2,804 / 2,804 步** |

新增步骤与原用例分开统计。首次受阻后单独复位 S 的场景，板端读到有效拍和计数 1，空阈值保持未置位。共同判定和签名比对的边界见下文。

## 两处改动

- **AXIS 计数。** 高性能模式首个 M 输出在等待接收时，S 端短复位曾清除计数中的唯一一拍。原 RTL 在 UVM 配置 1 报告 `HP_RETAIN`，当时 `TVALID=1`、计数为零、阈值标志为一。现在延迟一个读沿的两个占用位分别表示至少有一拍及还有第二拍。首次把 RAM 响应移交给 M 时，第一位归 M 复位管理，第二位随内部队列清空。仅 S 复位时已经呈现的一拍完整保留，仍允许在 S 复位中完成唯一一次握手。
- **BRAM 控制。** 仅 BRAM 分支用下一指针同步更新地址，用同步寄存器产生写通道选择和满空状态。每个有效写时钟上升沿仅在写请求有效且未满时写入。内部复位桥打开时，下降沿采样同步释放状态，以便第一笔合法上升沿写入不增加等待。读侧允许非空时重读队首，只有获准读才改变对外响应。这个保持寄存器和多路选择器会占用额外资源，读侧空闲但有积压时可能增加动态功耗。两个顶层的端口、参数顺序、握手、容量和读延迟均保留。LUTRAM 继续使用原读写路径。

写请求 `wr_en` 或 AXIS 的 `s_axis_tvalid` 必须由写时钟域同步驱动。上游若把异步清零状态组合到它们上面，应在完整工程复查 RAMB 单元的使能和写选通引脚。保留写时钟半周期时序分析。复位异步断言靠近上升沿时，已进入写端口的一次旧操作可能在 RAM 内完成，逻辑队列立即失效，系统不得依赖复位期间的 RAM 内容。若 `RESET_SYNC_EN=0`，外部复位桥负责同时清空、复位期间禁止写入、覆盖每个相关时钟至少一个上升沿并在各域同步释放。独立复位桥之间的物理时序仍需在目标系统检查。

## 仿真及实现记录

| 检查 | 结果 |
|---|---|
| [原 ModelSim UVM 1.2](../measurements/legacy.txt) | 17 组各跑 HP0 和 HP1，共 34 组通过。覆盖率数据按原记录保留。 |
| [原 ModelSim 扫描](../../results/rev4/sweep_summary.txt) | 26 组原生 FIFO 和 1 组 AXIS 联合测试通过。 |
| [最小深度](../../results/rev4/matrix_summary.txt)及[独立复位](../../results/rev4/axis_reset_summary.txt) | Icarus 224 项和 8 项通过。 |
| [新增原生对照](../measurements/equiv.txt) | 112 对 BRAM / LUTRAM。核对有效数据、握手、计数及阈值，检查复位忙撤销后实际写使能与写入许可一致。 |
| [新增 UVM](../../results/rev4/uvm.json) | 8 个配置分别驱动 BRAM 与 LUTRAM，合计 2,804 步。每个配置接收 64 拍、交付 56 拍、主动复位丢弃 8 拍。每组由独立队列记分板及两种实现互相比对。 |
| [Yosys 形式验证](../../results/rev4/formal_summary.txt)及[变异](../../results/rev4/mutation_summary.txt) | 两种读模式归纳成立，15 个预设变异均检出。边界为原生异步、1 位深 4、LUTRAM、HP0、初始共同复位，未证明新增 BRAM 或 AXIS 逻辑。 |
| [新增镜像控制器](../measurements/replay.txt)及[历史输入兼容性](../measurements/legacy_verification.txt) | Icarus 完整核对 2,804 步。原测试台 112 对、56 对严格签名、37 和 34 个寄存器交互均复现。 |
| [35T 新镜像](../measurements/images.csv) | Vivado 2022.2，8 个 RAMB18，WNS +6.499 ns，WHS +0.044 ns，16 组 Gray 总线偏斜检查，DRC 0 条。 |
| [独立 OOC 实现](../../results/rev4/ooc/summary.txt) | 4 个 RAMB36，写 100 MHz、读 125 MHz，32→64 位 FWFT HP1 和 64→32 位 Standard HP0。WNS +1.465 ns，WHS +0.069 ns，DRC 0 条。4 组 11 位 Gray 总线的 CDC-6 警告对应多位同步，已检查 8 ns 最大路径和总线偏斜。此处使用本地输入发射寄存器，外部接口时序须由完整设计确认。 |

新镜像首轮保持余量为 −0.105 ns，未输出测试位流。最终实现保留同步时钟路径检查，对 Gray 同步首级额外约束最小延迟并插入保持缓冲。不同设备、封装、速度等级和上游复位源需重新核对。旧基准和旧硬件日志保留原始来源，旧版源文件可在 Git 历史中查看。

为原 293 项重新制作的[十个镜像](../../results/rev4/legacy/implementation.csv)最小建立余量 +1.590 ns，最小保持余量 +0.027 ns，各镜像 DRC 均为零。fx1 实际使用 93 个 RAMB18 和 1 个 RAMB36。同步、异步测试驱动器在复位时将周期计数器保持为零，满八个周期才允许发起写入，去掉了外部复位忙标志到 RAM 写使能的组合路径。[同步顶层寄存器核对](../measurements/legacy_sync_mux.txt)覆盖全部 56 个同步状态字。

## 板端观测与边界

新镜像 ID 为 `46494638`。8 个 profile 的编号从高到低依次表示异步、三级同步、HP1，零分别表示同步、两级、HP0。测试场景包括首次呈现后 S 短复位、复位中握手、未呈现拍清除、满载后保留队首、单独 M 复位、共同复位、交错时钟与反压。每次写地址 0 选择配置，写 4 提交一步，读 8 和 12 获取 LUTRAM、BRAM 的独立原始值。每个返回字高 11 位为步号，低 21 位依次为有效载荷、写计数、读计数、满阈值、空阈值、S 就绪、M 有效。无效载荷置零。上位机逐步比对 UVM 的操作后采样值，复位断言与撤销各自独立占一步。UVM 还检查操作前的采样。

| 独立镜像 | 项数 | 核对内容 |
|---|---:|---|
| fs0、fs1、fs2、fs3 | 16、16、16、64 | 100 MHz，只读每对共同判定字。HP0 和 HP1 共用激励并联合判定。 |
| ft0、ft1、ft2、ft3 | 20、18、18、56 | 每对状态字及两路独立 HP 签名。保留原读写沿顺序，写 2.5 MHz，读约 4.167 或 1.786 MHz。 |
| fx1、fx2 | 35、34 | 原 27 项扫描和 8 项 AXIS 复位、34 组 UVM。每组比对槽号、步数、采样数、八个数据签名和一个状态签名。其中 AXIS 组合例含三个子例。 |

这 10 个镜像共 293 项。新增 8 个 profile 单列。签名有碰撞可能。门控时钟来自同一 50 MHz 源，UART 传输拉长部分时钟间隔，保留逻辑顺序，无法证明原有窄脉冲宽度、独立振荡器亚稳态余量或长时间吞吐。UVM 类和覆盖率只运行在模拟器。仅由下载后保存的 `runs/*/summary.json`、`packets.csv` 和逐包复验共同判定实测结果。

## 复现

在 IP 根目录运行，使用 ModelSim SE-64 10.5、UVM 1.2、64 位 GCC、Icarus、Vivado 2022.2、Python 3.10、psutil，以及 Yosys 或 yowasp-yosys。Vivado 路径可通过 `VIVADO_BAT` 覆盖，GCC 路径可通过 `FIFO_GCC_BIN` 覆盖。建议先备份本版结果再重新生成。重跑旧套件的脚本使用临时副本，输出留在 `results/rev4`。旧版自动回归的源文件指纹会变化，旧 bit 不能作为新 RTL 的验证依据。

```powershell
python -B scripts/rev4_compat.py --original --fixtures
python -B scripts/rev4_uvm.py
python -B demo/rev4/check.py
python -B demo/rev4/build.py
python -B demo/rev4/ooc.py
python -B demo/rev4/legacy/check.py
python -B demo/rev4/legacy/sync_check.py
python -B demo/rev4/legacy/test_host.py
python -B demo/rev4/legacy/build.py --jobs 3
python -B demo/rev4/legacy/summary.py
```

参阅[独立运行说明](../STANDALONE.md)。运行相应的板测后，使用 `python -B demo/rev4/audit.py` 离线检查本地生成的完整记录。
