# Config_ip_fifo architecture and integration

[English](ARCHITECTURE.md) | [中文架构说明](ARCHITECTURE_CN.md) | [Quick start](../README.md)

Use `full` and `empty` for native FIFO admission and `TVALID && TREADY` for AXI4-Stream transfers. Counts and thresholds describe a local view of occupancy. Their latency depends on the configuration. On AXI, an S-only reset preserves the beat already offered to M.

## 1. Clocks and resets

All reset inputs are active low. With the internal bridges enabled, reset assertion is asynchronous. Each bridge releases after `SYNC_STAGES` rising edges of its local clock. A stopped clock delays release. Drive both resets at startup, including the independent M reset on the AXI wrapper.

| Interface | Active clocks | Reset behavior |
|---|---|---|
| Native `config_fifo`, `FIFO_ASYNC=1`, `RESET_SYNC_EN=1` | `wclk`, `rclk` | Either reset flushes both domains. Each side observes its own `*_rst_busy`. |
| Native asynchronous FIFO, `RESET_SYNC_EN=0` | `wclk`, `rclk` | External logic must reset both sides together and release each reset synchronously to its clock. One-sided resets are unsupported. |
| Native `FIFO_ASYNC=0` | `wclk` only | `wrst_n` controls both sides. The core ignores `rclk` and `rrst_n`. Supply synchronous release externally if the bridge is disabled. |
| AXI `config_fifo_axis`, `FIFO_ASYNC=1` | S on `s_axis_aclk`, M on `m_axis_aclk` | Either reset flushes the internal FIFO. Only M reset can withdraw a presented beat. |
| AXI `FIFO_ASYNC=0` | Both channels use `s_axis_aclk` | Both reset inputs still apply. The independent M reset bridge releases on `s_axis_aclk`. Use one clock for both endpoints. |

During local reset the native write side forces `full=1` and the native read side forces `empty=1`. Wait for local busy to clear. Reset invalidates storage through control state. RAM contents and inactive output payloads can retain old values.

### AXI reset example

Suppose beats A, B and C are queued, A has `m_axis_tvalid=1` and M holds `m_axis_tready=0`. Resetting S discards B and C. A keeps its data, byte enables, user bits and last flag until its single handshake, even if M becomes ready during S reset. Fresh beats follow A. Resetting M alone or resetting both sides discards A as well.

For a packet abort, coordinate M reset with the downstream packet consumer. S-only reset can discard the suffix containing `TLAST` and leave the consumer waiting for the end of a packet. Check physical reset pulse widths and the crossing from the jointly reset RAM slot to the independently reset M slot, especially near a transfer edge.

## 2. Data path and capacity

```text
wr_en + din -> write controller -> banked dual-port RAM -> registered response
                                        ^                      |
                                read controller                +-- Standard -> valid, dout
                                                               +-- FWFT -> output + skid
                                                               +-- AXI -> held response -> M register
```

The three read paths are alternatives. The AXI wrapper instantiates a Standard core as `u_fifo`. It implements its own two read slots.

| Read path | When a word transfers | Storage beyond the RAM array |
|---|---|---|
| Standard, `FWFT_MODE=0` | An accepted `rd_en && !empty` requests a word. Sample the registered response with `valid` one cycle later. | No extra queued word after the read has been accepted. |
| Native FWFT, `FWFT_MODE=1` | A word is already visible when `valid=1`. A rising edge with `rd_en && valid` consumes it. | At most two read words across the output, skid and pending RAM response. |
| AXI4-Stream | Each channel transfers only on its own rising edge with `TVALID && TREADY`. | One held RAM response and one registered M beat. |

The native FWFT adapter enforces `out_valid + skid_valid + ram_valid <= 2` and prefetches when a slot will be free after this edge. The AXI path holds the registered RAM output when both slots are occupied. It can issue another read on the edge that moves the response into the M slot. Both paths can sustain one read per clock with a continuous supply of data. The first transfer after an empty interval still takes pointer visibility and prefetch time.

At equal widths, a filled FWFT or AXI path holds up to `WRITE_DEPTH + 2` words (`DEPTH + 2` on AXI). With a stopped read clock the extra slots may never fill. For unequal widths, count prefetch slots in **read words** and account for when a whole RAM group becomes reusable.

### Width conversion and RAM

- The wider word defines a group. The narrower word defines a lane. Supported write-to-read ratios are `1:1`, `1:2`, `2:1`, `1:4`, `4:1`, `1:8` and `8:1`. The group depth `WRITE_DEPTH / WRITE_RATIO` must be an integer power of two of at least four.
- Narrow writes become readable as a group only after its last lane arrives. With narrow reads, only the last lane releases the group to the writer. `FIRST_WORD_MSB=1` puts the first lane at the high end. Setting it to zero reverses the order. `rsub_q` follows the registered RAM response.
- `fifo_mem.v` leaves storage and read data registers unreset to support RAM inference. `MEM_TYPE="AUTO"` selects the block RAM branch at or above `BRAM_THRESHOLD_BITS` (default 4096 bits). AXI storage includes `TUSER`, `TLAST` and `TKEEP` as well as `TDATA`. Check the inferred primitives in the synthesis report.

## 3. Counts and threshold timing

`wr_data_count` counts write words in the write domain, including partial narrow writes. Prefetched words leave this count when the writer sees the read pointer advance. `rd_data_count` counts visible complete read words in the core plus occupied read slots for FWFT or AXI. A pending response can raise the count before the first output becomes valid. Asynchronous pointer synchronization delays each side's knowledge of the other.

| Parameter | Status timing |
|---|---|
| `HIGH_PERFORMANCE=0` (default) | The controllers use next pointers and next lane indices. Read slot occupancy is taken from the same sample. |
| `HIGH_PERFORMANCE=1` | A register after peer pointer conversion delays `wr_data_count`, `almost_full` and `prog_full` by one write edge. It delays `rd_data_count`, `almost_empty` and `prog_empty` by one read edge. FWFT and AXI slot occupancy are delayed to match. |

The pipeline leaves `full`, `empty`, transfer acceptance, `wr_ack`, `valid`, overflow, underflow and payload timing unchanged. AXI exposes the counts and programmable flags. Its handshakes also retain their original timing. The AXI pending slot and M slot each clear according to their own reset.

`almost_full` asserts at or above `WRITE_DEPTH - 1`, and `almost_empty` at or below one read word. The programmable comparisons are inclusive (`>= PROG_FULL_THRESH`, `<= PROG_EMPTY_THRESH`). With pipelining enabled, the last write can assert `full` one edge before the count reaches depth. Budget that extra edge and upstream reaction time when choosing a threshold.

## 4. Pointer crossing and timing constraints

Each controller registers a binary group address and its Gray encoding. With two clocks, only the Gray pointers cross through `fifo_cdc_sync` with `SYNC_STAGES >= 2`. The read controller compares the next read Gray code with the synchronized write code. The write controller compares its next Gray code with the synchronized read code after inverting the top two bits. A slower receiver may skip codes. Check one-bit transitions at the source. Single-clock mode compares the binary next pointers directly.

For each asynchronous FIFO, define both clocks after synthesis and source [config_fifo_cdc.tcl](../constraints/config_fifo_cdc.tcl) in the core scope. Use `current_instance u_fifo` inside an AXI wrapper, then return to the parent scope to handle `u_mrst_sync` separately. [check_cdc.tcl](../bench/vivado/check_cdc.tcl) shows the standalone and nested cases. For other synchronizer lengths adapt its M bridge pin count to `SYNC_STAGES`.

- Each registered Gray source to first synchronizer bit gets `set_max_delay -datapath_only`. Each entire direction gets one `set_bus_skew`. Both limits use `min(T_write, T_read)`. Check for clock group cuts or broader exceptions that override the intended paths.
- The script scopes false paths to the matched reset synchronizer clear pins and protected LUTRAM array-to-read-register crossings. Recheck matches after hierarchy or RAM changes. Keep timing checks on the rest of the reset distribution.
- `ASYNC_REG` and `SHREG_EXTRACT` guide implementation. Inspect synchronizer placement, reset-domain crossings, recovery/removal, setup and hold, and `report_bus_skew` after routing. Out-of-context checks exclude board I/O timing.

Size the array for the worst burst and downstream stall, allowing for write-to-read visibility, prefetch, and the return trip of the read pointer. Even a faster reader may release space too late for a short FIFO. Sweep relative clock phase, stalls and reset recovery under the intended traffic profile before choosing a legal group depth.

## 5. Reproducible checks

Run from the repository root with Python 3. The first two rows use Icarus Verilog. Formal and mutation checks use Yosys or YoWASP Yosys.

| Command | Checked scope and recorded result |
|---|---|
| `python scripts/run_matrix.py` | [224 configurations](../results/matrix_summary.txt) at group depth four. Each pair compares both status latencies. [check_fwft.py](../scripts/check_fwft.py) also explores a one-bit FWFT model with sampled reset. |
| `python scripts/run_axis_reset.py` | [Eight configurations](../results/axis_reset_summary.txt) combine both clock modes, both pipeline settings and two or three synchronization stages. The [test](../tb/sweep/axis_reset_tb.sv) checks independent resets, stalls, order, capacity, throughput and status. |
| `python scripts/run_formal.py` | [Temporal induction and reachability](../results/formal_summary.txt) cover the native asynchronous Standard and FWFT core with equal one-bit widths, depth four, LUTRAM, two synchronization stages, `HIGH_PERFORMANCE=0`, `RESET_SYNC_EN=0` and a common reset asserted initially. |
| `python scripts/run_mutation.py` | [15 selected faults detected](../results/mutation_summary.txt) in temporary RTL copies. Each required a reachable SAT counterexample within 20 global samples. |
| `vivado -mode batch -source bench/vivado/check_cdc.tcl` | [Three out-of-context synthesis checks](../results/cdc_summary.txt) verify the Gray path count, delay requirement and slack, and apply bus skew constraints. Inspect detailed reports in `build/cdc_reports/`. |

Append `-tclargs route` to the Vivado command to run placement and routing. Review `*.route.rpt`, `*.skew.rpt` and `*.routed.rpt` together. The test uses example clock buffer locations. Repeat these checks in the complete design with the actual clocks and I/O constraints.

The [formal harness](../tb/formal/async_fifo.svh) permits unrelated or simultaneous clock edges. It checks safety and data order under its stated assumptions. Other widths, the AXI wrapper, analog metastability and physical reset timing need separate verification. The [ModelSim sweep](../scripts/run_sweep.ps1) and [UVM suite](../scripts/run_uvm.ps1) provide additional traffic and flag tests.

## 6. Legacy design notes

Earlier `asyn_fifo/` variants motivated the full write guard, explicit parameter propagation and separate binary and Gray registers. `asyn_fifo_20260730/` and `asyn_fifo_20260802/` motivated synchronizer attributes, reset coordination, banked synchronous RAM, and matching the count and threshold samples. The former `sync_fifo/sync_fifo.v` interface is now covered by the shared single-clock configuration.

## References

1. C. E. Cummings, *Simulation and Synthesis Techniques for Asynchronous FIFO Design*, SNUG San Jose, 2002, Rev 1.2.
2. C. E. Cummings, *Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog*, SNUG Boston, 2008.
3. P. Satish, *FIFO Depth Calculation Made Easy*, Hardware Design Application Note.
4. AMD/Xilinx, *FIFO Generator v13.2 LogiCORE IP Product Guide (PG057)*.
