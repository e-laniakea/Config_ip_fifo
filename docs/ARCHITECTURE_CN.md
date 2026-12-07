# Config_ip_fifo 架构设计与旧版代码审计

[English](ARCHITECTURE.md) | [中文架构说明](ARCHITECTURE_CN.md)

## 1. 旧版代码审计

重构 `Config_ip_fifo` 前，对照异步 FIFO 与 CDC 规范 [1][2] 审计了原有 4 套历史代码：

| 旧版目录 | 原架构风格 | 发现的缺陷与缺失功能 | `Config_ip_fifo` 中的修复方案 |
|---|---|---|---|
| `asyn_fifo/`（2025-03） | Cummings Style #1（纯格雷码计数） | 1. **`fifomem` 缺少满状态写保护**：`wclken` 直接连接到 `winc`，FIFO 满时继续写会覆盖未读数据（Cummings Rev 1.2 第 12.2 节重点修复的经典缺陷）。<br>2. **`wptr_full.v` 敏感列表缺失 `wfull`**：`always @(wptr or winc)` 遗漏 `wfull`（即 Rev 1.2 中的 Mario da Costa 勘误）。<br>3. **顶层 `fifo.v` 未传递参数**：例化子模块时未传 `#(DSIZE, ASIZE)`，修改顶层位宽/深度无效。<br>4. **组合关键路径过长**：Style #1 每拍都要经过 `Gray → Bin → +1 → Gray`。 | 升级为 Cummings Style #2 双计数器（Binary + Gray 并行更新，`fifo_wptr_ctrl.v` / `fifo_rptr_ctrl.v`），严格门控 `wr_accept = wr_en & ~full_reg & ~wr_rst_busy`，所有参数自顶向下完整传递。 |
| `asyn_fifo_20260730/` | Cummings Style #2（对称位宽） | 修复了满写保护与参数传递，但仍缺少 `ASYNC_REG` 综合属性、复位同步器、Block RAM 推断（使用异步读 `assign rdata = mem[raddr]`）、数据量计数、`almost/prog` 标志、溢出/下溢检测以及 Standard/FWFT 模式切换。 | 新增 `fifo_cdc_sync.v`（含 `ASYNC_REG`/`SHREG_EXTRACT`）、`fifo_rst_sync.v`（含 `rst_busy`）、同步读 `fifo_mem.v`、完整标志位及可配置 `FWFT_MODE`。 |
| `asyn_fifo_20260802/` | 非对称 Style #2（`32 → 256`） | 1. **无法推断 FPGA Block RAM**：`fifomem.v` 采用组合异步读 `assign group_rdata[...] = MEM[raddr]`，导致 64 Kbit（`2048×32`）存储阵被迫用 Distributed LUT-RAM/FF 实现，无法映射 `RAMB18E1`/`RAMB36E1`。<br>2. **数据计数器滞后标志位 1 拍**：`fifo_data_count.v` 基于当前拍 `wbin`/`rbin` 寄存计数，而 `wfull`/`rempty` 基于 `wbinnext`/`rbinnext` 寄存，造成 `wr_data_count`/`rd_data_count` 与满空标志存在 1 周期相位错位；且使用 `* WRITE_RATIO` 而非移位。<br>3. **缺少 `ASYNC_REG` 与 `SHREG_EXTRACT = "NO"`**：Vivado 可能将两级同步寄存器打散布局或打包进 SRL 移位寄存器，显著降低 MTBF。<br>4. **缺少复位同步与跨时钟域复位保护（`wr_rst_busy`/`rd_rst_busy`）**（见 [2] Sec. 5.5）。<br>5. **写死异步读 FWFT**：`rd_data_vld` 仅为 `~rempty_next`，不支持 Standard 模式，且组合读存在空槽写毛刺泄露风险。<br>6. **缺少工程化标志与可配置性**：无 `almost_full/empty`、`prog_full/empty`、`wr_ack`、`overflow/underflow`、同步模式、`SYNC_STAGES` 配置及 AXI4-Stream 封装。 | 重构 `fifo_mem.v` 为 `posedge rclk` 同步读（真 `RAMB18E1`/`RAMB36E1` 推断 + `LUTRAM` 可选），基于 `wbinnext`/`rbinnext` 与精确移位消除计数 1 拍错位，新增零气泡 `fifo_fwft_adapter.v`、复位同步桥、完整状态标志与 `config_fifo_axis.v`。 |
| `sync_fifo/sync_fifo.v`（2026-09） | 单时钟同步 FIFO | 1. **端口命名与异步 FIFO 不统一**，无法通过参数切换复用。<br>2. **阻塞 Block RAM 推断**：RAM 写块内包含异步复位条件 `if (!i_rst && write_accept)`，且输出 `o_data` 带异步复位，导致 Vivado 无法吸收 BRAM 输出寄存器。 | 通过 `FIFO_ASYNC = 0` 统一集成到 `config_fifo.v`，复用同一套端口、标志位、BRAM/LUTRAM 存储体与 FWFT 适配器，零 CDC 额外开销。 |

---

## 2. `Config_ip_fifo` 硬件架构

```text
                       写时钟域 (wclk)                           |                       读时钟域 (rclk)
                                                                 |
  wrst_n ──┬──► [fifo_rst_sync] ──► wrst_n_int, wr_rst_busy      |  rrst_n ──┬──► [fifo_rst_sync] ──► rrst_n_int, rd_rst_busy
           └────────────── (联合异步拉低复位) ────────────────────┼───────────┘
                                                                 |
  wr_en ──► [fifo_wptr_ctrl] ──► wptr (格雷码) ───────────────────┼──► [fifo_cdc_sync (ASYNC_REG)] ──► rq2_wptr
  din   ──┐  • Style #2 双指针     • full / almost_full          |                                        │
          │  • wr_data_count       • prog_full / wr_ack / ovf    |                                        ▼
          │  • wr_accept, waddr, wsub                            |     wq2_rptr ◄── [fifo_cdc_sync] ◄── [fifo_rptr_ctrl]
          ▼                                                      |                                        │  • Style #2 双指针
   ┌─────────────────────────────────────────────────────────────┼────────────────────────────────────┐   │  • core_empty / rd_data_count
   │             fifo_mem (同步简单双口 RAM, SDP)                 │  posedge rclk 同步寄存输出          │◄──┘  • raddr, rsub, core_rd_accept
   │  BANK_COUNT ∈ {1,2,4,8} | BRAM (RAMB18/36) 或 LUT-RAM       │  支持 MSB-first / LSB-first 拼包    │
   └─────────────────────────────────────────────────────────────┼────────────────────────────────────┘
                                                                 |                  │ mem_rdata (1 周期同步读)
                                                                 |                  ▼
                                                                 |        ┌───────────────────────┐
                                                                 |        │ FWFT_MODE == 1 ?      │
                                                                 |        │  是: fifo_fwft_adapter│──► dout, valid, empty,
                                                                 |        │      (2 级预取滑槽)    │    almost_empty, prog_empty,
                                                                 |        │  否: 直接旁路输出      │    rd_data_count, underflow
                                                                 |        └───────────────────────┘
```

### 2.1 格雷码 Style #2 读写指针控制器（`fifo_wptr_ctrl.v`、`fifo_rptr_ctrl.v`）
- **Binary + Gray 并行双计数器**：每拍按完整组更新二进制指针（`wbinnext = wbin + write_group_done`），同步生成格雷码指针（`wgraynext = (wbinnext >> 1) ^ wbinnext`），RAM 地址直接取 `wbin[ADDR_WIDTH-1:0]`，彻底移除 Gray→Bin 组合延迟。
- **标准异步满空判定**：
  - `rempty_next = (rgraynext == rq2_wptr)`
  - `wfull_next = (wgraynext == {~wq2_rptr[ADDR_WIDTH:ADDR_WIDTH-1], wq2_rptr[ADDR_WIDTH-2:0]})`
- **同拍对齐的精确数据计数**：`wr_data_count` 和 `rd_data_count` 分别由 `wbinnext`/`wsub_next` 和 `rbinnext`/`rsub_next` 计算并在与 `full`/`empty` 同一拍寄存，消除旧版 1 拍相位错位。
- **单时钟同步模式（`FIFO_ASYNC = 0`）**：通过 `generate` 自动裁剪两路 `fifo_cdc_sync` 同步器，直接比较 `wbinnext` 与 `rbinnext`，零同步延迟、零多余触发器。

### 2.2 抗亚稳态 CDC 同步器（`fifo_cdc_sync.v`）
- 支持可配置级数 `SYNC_STAGES ≥ 2`（默认 2 级，高频场景可设为 3 级以上）。
- 强制标注 `(* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *)`，确保 Vivado 将各级同步寄存器紧邻放置在同一个 Slice 中且不转换为 SRL 移位寄存器，最大化 MTBF。

### 2.3 异步断言 / 同步释放复位桥（`fifo_rst_sync.v`）
- 采用异步断言 / 同步释放复位同步器 [2]（Sec. 5.5）。
- 异步模式且 `RESET_SYNC_EN=1` 时，`wrst_n & rrst_n` 异步清空两端，各时钟域经 `SYNC_STAGES` 拍后独立同步释放。设为 `0` 时，外部必须同时清空两域、分别同步释放，严禁单侧复位后继续读写旧队列。
- 复位释放期间输出 `wr_rst_busy` / `rd_rst_busy` 屏蔽读写使能并拉高 `full`/`empty`，杜绝跨时钟域复位不同步导致的指针错乱。

### 2.4 同步非对称双口存储体（`fifo_mem.v`）
- 通过 `BANK_COUNT = GROUP_WIDTH / LANE_WIDTH` 独立子 Bank 支持 `1:1`、`1:2`、`2:1`、`1:4`、`4:1`、`1:8`、`8:1` 全向非对称位宽。
- **真正推断 Block RAM**：读写进程均不带异步复位，`posedge rclk` 寄存输出 `rdata_q`，使 Vivado 在 `MEM_TYPE = "BRAM"`（或 `"AUTO"` 且总容量 `≥ BRAM_THRESHOLD_BITS`）时直接映射 `RAMB18E1`/`RAMB36E1`，在 `"LUTRAM"` 时映射分布式 RAM + 寄存输出。
- **可配置打包顺序**：`FIRST_WORD_MSB = 1` 与 Xilinx FIFO Generator（PG057）及 `asyn_fifo_20260802` 保持一致；`FIRST_WORD_MSB = 0` 支持 LSB 优先打包。宽转窄读取（`READ_RATIO > 1`）对子地址 `rsub_q` 在 `posedge rclk` 同步打拍，确保多路复用与同步 RAM 读数据严格对齐。

### 2.5 零气泡 2 级预取 FWFT 适配器（`fifo_fwft_adapter.v`）
- 在保持 BRAM/LUT-RAM 1 周期同步读的前提下，实现零延迟首字直通（`FWFT_MODE = 1`）与 100% 满吞吐连续读取。
- 内部维护 3 个状态标志（`out_valid`、`skid_valid`、`ram_valid`），始终满足守恒不变量：
  `adapter_occ = out_valid + skid_valid + ram_valid ≤ 2`
- 当管道剩余空间非零时组合发出预取请求（`core_rd_en = !core_empty && !rd_rst_busy && (next_occ < 2)`），且读侧计数 `rd_data_count = core_rd_data_count + adapter_occ` 严格守恒。
- 与 Xilinx FIFO Generator PG057 一致，FWFT 2 级预取缓冲提供额外 `+2` 字有效容量（1:1 位宽下有效深度为 `WRITE_DEPTH + 2`）。

### 2.6 分域时序约束（`constraints/config_fifo_cdc.tcl`）
- 摒弃危险的全局 `set_false_path`（全局 false path 会导致格雷码多 bit 间走线偏斜失控，破坏单 bit 翻转前提），改用：
  - 对 `u_wptr_ctrl/wptr_reg* → u_sync_w2r/sync_pipe_reg[0]*` 与 `u_rptr_ctrl/rptr_reg* → u_sync_r2w/sync_pipe_reg[0]*` 施加 `set_max_delay -datapath_only`，上限为 `min(T_wclk, T_rclk)`。
  - 仅对复位同步器的异步清零端（`u_*rst_sync/rst_pipe_reg*/CLR`）以及受格雷码空满协议保护的分布式 LUT-RAM 跨时钟域数组路径（`u_mem/*G_LUTRAM.mem_reg* → u_mem/*G_LUTRAM.rdata_q_reg*`）施加精准 `set_false_path`。

---

## 3. 真实硬件 CDC 深度余量分析

经典 FIFO 深度计算公式 [3] 假设 **指针跨时钟域同步延迟为零**：

- 理论公式：`D_min = B - floor(B × T_wr_eff / T_rd_eff)`（其中 `B` 为最坏背靠背突发长度）。
- 典型例子：Case 1（`80 → 50 MHz`、`B = 120`、无空闲）理论值为 `45`；Case 5（`30 → 50 MHz`）与 Case 7（`30 → 30 MHz`）理论值仅为 `1`。

在真实异步 FPGA 硬件中，指针跨时钟域存在不可忽略的 **往返同步 + 预取延迟**：
1. **写到读可见延迟（`T_w2r`）**：写指针打拍 + `SYNC_STAGES` 级读域同步 + 同步 BRAM/FWFT 预取（`Config_ip_fifo` 约 `2 wclk + 4 rclk`，Xilinx `fifo_generator` v13.2 BRAM FWFT 多约 `1~2 rclk`）。在此期间写端已提前写入若干数据，使实际峰值占用高于理论值 `ceil(T_w2r / T_wr_eff)` 字。
2. **读到写空间释放延迟（`T_r2w`）**：即便读频高于写频（如 Case 5、Case 7），如果 `WRITE_DEPTH` 小于往返延迟 `T_w2r + T_r2w` 内的在途字数，写端仍会短暂触发 `full` 停顿。

UVM 1.2 与 Vivado XSim 实测在两款 IP 上同时印证了这一工程规律：
- **Case 5（`30 → 50 MHz`，理论 `D_min = 1`）**：`Config_ip_fifo` 实测峰值 **4 字**，Xilinx FIFO 实测峰值 **6 字**；深度取 `4` 时因 `T_r2w` 往返延迟产生满停顿，深度取 `16` 时零停顿流式通过（这也正是 Xilinx FIFO Generator 强制异步最小深度为 `16` 的根本原因）。
- **Case 1（`80 → 50 MHz`，理论 `D_min = 45`）**：`Config_ip_fifo` 实测峰值 **50 字**，Xilinx FIFO 实测峰值 **52 字**，均比理论值高 `5~7` 字，选用 `WRITE_DEPTH = 64` 即可完全覆盖。
- **工程选型建议**：实际异步 FIFO 深度应按 `D_min + ceil((T_w2r + T_r2w) / T_wr_eff)` 向上取 2 的整数次幂，且双时钟流式传输场景建议深度 `≥ 16`。

---

## 参考资料

1. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*, SNUG San Jose, 2002 (Rev 1.2).
2. C. E. Cummings, *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG Boston, 2008.
3. P. Satish, *"FIFO Depth Calculation Made Easy"*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.
