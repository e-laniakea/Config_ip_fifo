# Config_ip_fifo 架构与接入说明

[English](ARCHITECTURE.md) | [中文架构说明](ARCHITECTURE_CN.md) | [快速上手](../README_CN.md)

原生 FIFO 用 `full` 和 `empty` 判断能否读写。AXI4-Stream 用 `TVALID && TREADY` 判断是否完成传输。计数和阈值反映各自时钟域看到的占用量，延迟随配置变化。AXI 封装中，单独复位 S 端会保留已经送到 M 端等待握手的那一拍。

## 1. 时钟与复位

所有复位输入均为低有效。启用内部复位桥时，复位异步生效，各复位桥在本域经过 `SYNC_STAGES` 个时钟上升沿后同步释放。时钟停摆会延迟释放。上电时请复位两端，尤其要确保 AXI 封装的 M 端独立复位桥得到有效复位。

| 接口 | 生效的时钟 | 复位行为 |
|---|---|---|
| 原生 `config_fifo`，`FIFO_ASYNC=1`，`RESET_SYNC_EN=1` | `wclk` 和 `rclk` | 任一端复位都会清空两域。各端分别观察本域 `*_rst_busy`。 |
| 原生异步 FIFO，`RESET_SYNC_EN=0` | `wclk` 和 `rclk` | 外部电路必须同时复位两域，再分别按本域时钟同步释放。不支持单侧复位。 |
| 原生 `FIFO_ASYNC=0` | 仅 `wclk` | `wrst_n` 控制两端。内核忽略 `rclk` 和 `rrst_n`。禁用复位桥时，外部负责同步释放。 |
| AXI `config_fifo_axis`，`FIFO_ASYNC=1` | S 端用 `s_axis_aclk`，M 端用 `m_axis_aclk` | 任一端复位都会清空内部 FIFO。只有 M 端复位才能撤回已经呈现的拍。 |
| AXI `FIFO_ASYNC=0` | 两端都用 `s_axis_aclk` | 两个复位输入均生效。独立的 M 端复位桥也按 `s_axis_aclk` 释放。上下游应使用同一时钟。 |

在本域复位期间，原生写侧强制 `full=1`，原生读侧强制 `empty=1`。等本域忙信号撤销后再访问。复位通过控制状态使旧数据失效，RAM 和无效输出上的数据可能仍保留旧值。

### AXI 单侧复位示例

假设 A、B、C 依次排队，M 端已经给出 A，且 `m_axis_tvalid=1`、`m_axis_tready=0`。此时单独复位 S 端将丢弃 B 和 C。A 的数据、字节有效位、用户位和包尾标志保持不变，直到完成一次握手。即使 S 端仍在复位，M 端也可以接收 A。复位后新写入的数据排在 A 之后。若单独复位 M 端或同时复位两端，A 也会失效。

要取消整包，请协调 M 端和下游收包逻辑一起复位。仅复位 S 端可能丢弃含 `TLAST` 的后半包，使下游一直等待包尾。上板前需检查实际复位脉宽，以及联合复位的 RAM 响应寄存器到独立复位的 M 输出寄存器之间的跨复位域路径，重点检查复位靠近传输边沿的情形。

## 2. 数据通路与容量

```text
wr_en + din -> 写指针控制器 -> 分组双口 RAM -> 同步读响应
                                 ^               |
                            读指针控制器          +-- Standard -> valid, dout
                                                 +-- FWFT -> 输出寄存器和备用寄存器
                                                 +-- AXI -> 保持 RAM 响应 -> M 输出寄存器
```

三条读通路按接口与配置选择。AXI 封装内部的 `u_fifo` 使用 Standard 模式，封装本身提供两个读侧存储位置。

| 读通路 | 何时传输 | RAM 阵列外的排队容量 |
|---|---|---|
| Standard，`FWFT_MODE=0` | 在 `rd_en && !empty` 时接受读请求，一拍后按 `valid` 采样寄存输出。 | 已经受理的读请求不再占用队列容量。 |
| 原生 FWFT，`FWFT_MODE=1` | `valid=1` 时首字已在输出端。在 `rd_en && valid` 的上升沿取走该字。 | 输出、备用和待返回 RAM 数据合计最多两个读字。 |
| AXI4-Stream | 各通道在本域上升沿且 `TVALID && TREADY` 时完成一次传输。 | 一拍可保持的 RAM 响应和一拍寄存的 M 端输出。 |

原生 FWFT 适配器满足 `out_valid + skid_valid + ram_valid <= 2`，当本拍取数后仍有空位时发起预取。AXI 的两个位置都占用时，RAM 寄存输出保持不变。RAM 响应移入 M 端寄存器的同一拍即可发起下一次读取。两条通路在持续有数据时都可每拍输出一个字。空队列写入首字后，仍需等待指针对读侧可见，并完成预取。

等位宽时，填满的 FWFT 或 AXI 通路最多容纳 `WRITE_DEPTH + 2` 个字，AXI 参数名为 `DEPTH + 2`。若读时钟停摆，额外两个位置未必能利用。非对称位宽时，预取容量按**读字**计算，还要考虑整组 RAM 何时可供写端复用。

### 位宽转换与 RAM

- 较宽的字定义一组，较窄的字定义组内一个分段。支持的写读位宽比为 `1:1`、`1:2`、`2:1`、`1:4`、`4:1`、`1:8` 和 `8:1`。组深度 `WRITE_DEPTH / WRITE_RATIO` 必须整除，结果为不小于 4 的 2 的幂。
- 窄写宽读时，最后一个分段写入后整组才可读。宽写窄读时，读完最后一个分段才会向写端释放整组。`FIRST_WORD_MSB=1` 表示首个分段放在高位，设为 0 则低位优先。`rsub_q` 随同步 RAM 输出一起寄存。
- `fifo_mem.v` 的存储数组和读数据寄存器不带复位，以利于 RAM 推断。`MEM_TYPE="AUTO"` 在总容量达到 `BRAM_THRESHOLD_BITS` 时选择块 RAM 分支，默认阈值为 4096 位。AXI 的存储位宽还包括 `TUSER`、`TLAST` 和 `TKEEP`。实际映射的器件原语请查看综合报告。

## 3. 计数与阈值时序

`wr_data_count` 按写字统计，包含尚未凑齐一组的窄写数据。写侧看到读指针推进后，对应的预取数据才从写侧计数中扣除。`rd_data_count` 包含读侧可见的完整读字以及 FWFT 或 AXI 已占用的读侧位置。RAM 响应尚未送到输出端时，计数就可能已经非零。异步模式下，两端看到对方的指针变化都存在同步延迟。

| 参数 | 状态信号时序 |
|---|---|
| `HIGH_PERFORMANCE=0`，默认值 | 控制器按下一拍指针与组内分段位置计算，读侧预取占用量与之对齐。 |
| `HIGH_PERFORMANCE=1` | 在对端指针转换后增加寄存器。`wr_data_count`、`almost_full`、`prog_full` 延迟一个写时钟上升沿。`rd_data_count`、`almost_empty`、`prog_empty` 延迟一个读时钟上升沿。FWFT 和 AXI 的读侧占用量也同步延迟。 |

该流水级保持 `full`、`empty`、读写受理、`wr_ack`、`valid`、上溢、下溢及数据时序不变。AXI 封装对外提供计数和可编程阈值标志，握手时序同样保持不变。AXI 的待返回 RAM 数据和 M 端输出各自按对应复位信号清零占用状态。

`almost_full` 在写侧计数达到 `WRITE_DEPTH - 1` 时置位，`almost_empty` 在读侧计数小于等于 1 时置位。可编程阈值比较包含等号，即 `>= PROG_FULL_THRESH` 和 `<= PROG_EMPTY_THRESH`。启用流水级后，最后一次写入可能使 `full` 比计数到达深度提前一拍。按阈值控制上游时，请给这一拍和上游响应时间留出余量。

## 4. 指针跨域与时序约束

各控制器将二进制组地址和对应格雷码分别寄存。双时钟模式下，读写指针以格雷码形式通过 `fifo_cdc_sync` 跨域，要求 `SYNC_STAGES >= 2`。读侧比较下一读指针与同步后的写指针来判空。写侧将同步后的读指针最高两位取反，再与下一写指针比较来判满。低速接收端可能跳过中间码值，单比特变化断言应放在源端。单时钟模式直接比较下一拍二进制指针。

针对每个异步 FIFO，综合后先定义两个时钟，再进入内核实例作用域，用 `source` 加载 [config_fifo_cdc.tcl](../constraints/config_fifo_cdc.tcl)。AXI 封装内先执行 `current_instance u_fifo`，加载后回到上级作用域单独处理 `u_mrst_sync`。[check_cdc.tcl](../bench/vivado/check_cdc.tcl) 提供独立和嵌套实例示例。若改变同步级数，请将示例中的 M 复位桥引脚数量检查改为对应的 `SYNC_STAGES`。

- 每个格雷码源寄存器到第一级同步器相应位施加 `set_max_delay -datapath_only`。每个方向的整组总线施加一条 `set_bus_skew`。两者上限均为 `min(T_write, T_read)`。检查顶层时钟分组和范围更广的例外是否覆盖这些路径。
- 脚本将假路径限定在匹配到的复位同步器清零端，以及指针协议保护的 LUTRAM 阵列到读数据寄存器的跨域路径。层级或 RAM 改动后应复核匹配结果，保留其余复位分发路径的时序检查。
- `ASYNC_REG` 与 `SHREG_EXTRACT` 用于引导实现。布线后仍需复核同步器布局、跨复位域路径、恢复与移除时间、建立与保持时间，以及 `report_bus_skew`。独立综合检查不覆盖板级 I/O 时序。

选深度时，应按最坏突发长度和下游最长停顿估算积压量，再考虑写指针对读侧可见的延迟、预取时间和读指针返回写侧的延迟。即使读时钟更快，短 FIFO 也可能来不及释放空间。可先在目标业务流量下扫描相位、停顿和复位恢复，再确定满足约束的组深度。

## 5. 可复现验证

在仓库根目录运行下列命令。前两项使用 Python 3 和 Icarus Verilog，形式验证与变异测试使用 Python 3 和 Yosys 或 YoWASP Yosys。

| 命令 | 检查范围与已记录结果 |
|---|---|
| `python scripts/run_matrix.py` | 最小组深度 4 下的 [224 组配置](../results/matrix_summary.txt)，成对比较两种状态延迟。同时用 [check_fwft.py](../scripts/check_fwft.py) 遍历一位数据、按时钟采样复位的 FWFT 模型。 |
| `python scripts/run_axis_reset.py` | [8 组配置](../results/axis_reset_summary.txt) 覆盖两种时钟模式、两种流水设置和两级或三级同步器。[测试代码](../tb/sweep/axis_reset_tb.sv) 检查独立复位、反压、顺序、容量、吞吐和状态信号。 |
| `python scripts/run_formal.py` | [时序归纳与可达性检查](../results/formal_summary.txt) 覆盖原生异步 Standard 和 FWFT，限定读写均为一位、深度 4、LUTRAM、两级同步、`HIGH_PERFORMANCE=0`、`RESET_SYNC_EN=0`，初始共同复位。 |
| `python scripts/run_mutation.py` | 在临时 RTL 副本中注入的 [15 个指定故障均被检出](../results/mutation_summary.txt)。每个故障都要求在 20 个全局采样步内找到可达的 SAT 反例。 |
| `vivado -mode batch -source bench/vivado/check_cdc.tcl` | [3 组独立综合检查](../results/cdc_summary.txt) 验证格雷码路径数量、延迟要求与裕量，并施加总线偏斜约束。详细报告在 `build/cdc_reports/`。 |

在 Vivado 命令末尾追加 `-tclargs route` 可执行布局布线。请结合 `*.route.rpt`、`*.skew.rpt` 和 `*.routed.rpt` 查看结果。该脚本使用示例时钟缓冲器位置，完整工程仍需在实际时钟和 I/O 约束下复核。

[形式验证环境](../tb/formal/async_fifo.svh) 允许两个时钟独立变化或同时出现边沿，在给定假设下检查安全属性和数据顺序。其他位宽、AXI 封装、模拟亚稳态和物理复位时序仍需分别验证。[ModelSim 参数扫描](../scripts/run_sweep.ps1) 和 [UVM 回归](../scripts/run_uvm.ps1) 可补充业务流量与标志位测试。

## 6. 历史设计说明

早期 `asyn_fifo/` 的经验促使本版增加满写保护、显式传递参数，并分别寄存二进制和格雷码指针。`asyn_fifo_20260730/` 与 `asyn_fifo_20260802/` 的改进点包括同步器属性、两域复位协调、分组同步 RAM，以及计数与阈值对齐。旧 `sync_fifo/sync_fifo.v` 的单时钟场景已由共用内核覆盖。

## 参考资料

1. C. E. Cummings, *Simulation and Synthesis Techniques for Asynchronous FIFO Design*, SNUG San Jose, 2002, Rev 1.2.
2. C. E. Cummings, *Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog*, SNUG Boston, 2008.
3. P. Satish, *FIFO Depth Calculation Made Easy*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.
