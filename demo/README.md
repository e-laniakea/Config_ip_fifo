# FIFO · DaVinci Pro A7-A 35T

[Open fifo_demo.xpr](prj/fifo_demo.xpr) · [中文说明](#中文说明) · [English](#english) · [Tcl](build.tcl)

## 中文说明

使用 PLL 生成 50、75、100 MHz 时钟。工程包含 50 MHz 写入域、75 MHz 读取域和 100 MHz 矩阵测试逻辑。实现前自动加载 FIFO 的跨时钟约束。

1. 完整克隆本仓库，在 Vivado 2022.2 打开 `demo/prj/fifo_demo.xpr`。器件为 `xc7a35tfgg484-2`，顶层为 `fifo_demo`。
2. 选择 **Generate Bitstream**，生成 `demo/prj/fifo_demo.runs/impl_1/fifo_demo.bit`。用 Hardware Manager 连接 JTAG，选择 **Program Device** 下载到易失配置存储器。
3. 用板载 CH340 打开 115200、8N1，关闭流控。十六进制发送下表请求，检查返回的标识。确认板卡型号和引脚与 [board.xdc](common/board.xdc) 一致。

[基础工程本次布局布线结果](measurements/base_timing.csv) · Vivado 2022.2 · WNS +1.494 ns · WHS +0.047 ns

## English

The PLL supplies 50 MHz writes, 75 MHz reads and a 100 MHz matrix sequencer. The project applies the FIFO CDC constraints before implementation.

1. Clone the entire repository and open `demo/prj/fifo_demo.xpr` in Vivado 2022.2. Target `xc7a35tfgg484-2` with top `fifo_demo`.
2. Select **Generate Bitstream**. In Hardware Manager, use **Program Device** to load `demo/prj/fifo_demo.runs/impl_1/fifo_demo.bit` over JTAG into volatile SRAM.
3. Check the board against [board.xdc](common/board.xdc). Open the onboard CH340 at 115200 baud, 8N1, no flow control. Send the hexadecimal request below and compare the ID.

| 读取 / Read | 请求 / Request (hex) | 预期响应 / Expected reply (hex) | ID |
|---|---|---|---|
| `0xFF00` | `A5 52 00 FF 00 00 00 00 98` | `5A 00 31 46 49 46 82` | `0x46494631` |

### 从源码重建 / Rebuild from source

在 Vivado 命令行从仓库根目录执行。第一条 Vivado 命令在 `demo/vivado/` 创建工程，第二条完成综合、实现和时序检查，输出 `demo/fifo_demo.bit` 及 `demo/reports/`。如需验证随仓库提供的 XPR，给第二条加 `-tclargs prj`。

From the repository root in a Vivado shell, the first Vivado command prepares `demo/vivado/`. The second builds `demo/fifo_demo.bit` and writes timing and implementation reports to `demo/reports/`. Append `-tclargs prj` to build the included XPR instead.

```powershell
cd demo
vivado -mode batch -source build.tcl -tclargs create
vivado -mode batch -source build.tcl
```

### 在电脑上仿真 / Simulate locally

从仓库根目录运行，需 Python 3.10+ 和 Icarus Verilog，FFT 还需 NumPy。Run from the repository root with Python 3.10+ and Icarus Verilog on PATH. FFT also requires NumPy.

```powershell
python -B demo/sim/check.py
```

### 板级回归 / Board regression

11 个回归位流，原 293 项和 2,804 个新步骤均匹配。新增 AXI4-Stream 测试在 8 个配置中并行核对 BRAM 与 LUTRAM。门控时钟回放不测量亚稳态概率。 [验证说明](rev4/README_CN.md) · [详细清单](../results/rev4/board.csv)

Eleven regression images matched all 293 existing checks and 2,804 new steps. Eight AXI4-Stream profiles compare BRAM and LUTRAM. Gated-clock replay does not measure metastability rates. [Verification notes](rev4/README.md) · [Run details](../results/rev4/board.csv)

[分组 / Groups](measurements/groups.csv) · [逐项 / Details](measurements/comparison.csv) · [镜像 SHA-256 与时序 / Timing and hashes](measurements/images.csv)

[独立运行器 / Standalone runner](STANDALONE.md) 使用回归专用位流，和基础工程分开构建。保存原始串口日志和位流的目录由本地运行生成。The regression images have their own top modules. Run the following from the repository root to regenerate one reference and image without touching the board. Use the local runner instructions for explicit JTAG programming and packet replay.

```powershell
python -B demo/standalone.py fifo --build
python -B demo/standalone.py fifo --check
```
