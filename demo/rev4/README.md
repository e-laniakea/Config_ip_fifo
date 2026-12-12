# FIFO revision 4

See the [case data](../measurements/comparison.csv) and [image digests](../measurements/images.csv). Use the [standalone runner](../STANDALONE.md) to generate fresh images and capture your own packet logs before replay.

[中文](README_CN.md) · [IP integration](../../README.md) · [Original failure](../measurements/baseline_failure.txt) · [UVM reference](../../results/rev4/uvm.json)

## Board results · 2026-12-12

Eleven fresh images ran sequentially on a DaVinci Pro A7-A with XC7A35T and COM8. The [hardware index](../../results/rev4/board.csv) identifies each log folder and records SHA-256 digests for bitstreams and packets. Independent offline verification checked 39,866 request/response exchanges. All 44 deliberately corrupted request CRCs were rejected with the scratch register unchanged.

| Measured scope | Matched |
|---|---:|
| [Original UVM replay](../../results/rev4/board.csv) | 34 / 34 |
| [Original sweep and AXIS reset cases](../../results/rev4/board.csv) | 35 / 35 |
| Original minimum-depth matrix, synchronous and asynchronous | 112 / 112 + 112 / 112 |
| Original cases deduplicated by group and ID | **293 / 293** |
| [Eight new UVM profiles](../../results/rev4/board.csv), with separate BRAM and LUTRAM readback per step | **2,804 / 2,804 steps** |

New steps are counted separately. On the S-only reset immediately after the first stall, hardware retained VALID, count one and a deasserted empty threshold. See the limitations of joint verdicts and signatures below.

## Changes

**AXIS count.** In the original high-performance mode, an S-only reset immediately after presentation of a stalled first beat temporarily erased its read count. In profile 1 the new UVM scoreboard reported `HP_RETAIN` with VALID asserted, count zero and the empty threshold asserted. The two delayed occupancy bits now encode at least one and at least two beats. When the first RAM response moves to M, the M reset already owns the first bit. The S reset can discard a second, unpresented response. The held beat can handshake exactly once during S reset.

**BRAM controls.** Only the BRAM path uses synchronous address, write-lane, full and empty registers computed from the next state. A request can write on an active rising edge only when space is available. With the internal bridge enabled, the falling edge samples synchronized reset release, preserving the first legal write edge. The RAM may reread a nonempty head while stalled. Only an accepted read changes the visible response. The response register and multiplexer cost resources. Repeated reads can increase dynamic power. Both top-level interfaces retain their port and parameter order, handshake, capacity and read latency. The distributed RAM datapath remains the original one.

Drive `wr_en` and `s_axis_tvalid` from synchronous write-domain logic. Check RAMB enable and lane-select fan-in again if an upstream asynchronous reset can change these signals. Time both write-clock edges. When asynchronous reset asserts close to a write edge, an operation already presented to the port can still reach the array. The logical queue is invalidated. No component may rely on array contents during reset. When bypassing the bridge with `RESET_SYNC_EN=0`, coordinate both resets, suppress writes during reset, cover a rising edge in each relevant domain, then release synchronously in each domain. Review physical reset-domain crossings in the integrated design.

## Simulation and implementation

| Check | Evidence |
|---|---|
| [Original ModelSim UVM 1.2](../measurements/legacy.txt) | 17 scenarios in HP0 and HP1, 34 passing runs. The log retains the original coverage values. |
| [Original ModelSim sweep](../../results/rev4/sweep_summary.txt) | 26 native configurations and one combined AXIS test passed. |
| [Minimum depth](../../results/rev4/matrix_summary.txt) and [independent resets](../../results/rev4/axis_reset_summary.txt) | 224 configurations and eight AXIS cases passed in Icarus. |
| [Additional native equivalence](../measurements/equiv.txt) | 112 BRAM/LUTRAM pairs checked valid data, handshakes, status and write admission after reset busy deassertion. |
| [New UVM](../../results/rev4/uvm.json) | Eight profiles drove BRAM and LUTRAM together for 2,804 steps. Each accepted 64 beats, delivered 56 and flushed eight intentionally. An independent queue scoreboard checked ordering alongside the two-implementation comparison. |
| [Yosys formal](../../results/rev4/formal_summary.txt) and [mutations](../../results/rev4/mutation_summary.txt) | Both read modes passed induction and all 15 injected mutations were detected. This scope covers the native asynchronous 1-bit, depth-4 LUTRAM FIFO in HP0 with a common initial reset. It excludes the new BRAM and AXIS paths. |
| [Register backend](../measurements/replay.txt) and [original reference compatibility](../measurements/legacy_verification.txt) | All 2,804 steps reproduced in Icarus. 112 pair checks, 56 strict signature pairs and the 37 + 34 replay instances matched their reference. |
| [New 35T image](../measurements/images.csv) | Vivado 2022.2, eight RAMB18s, WNS +6.499 ns, WHS +0.044 ns, 16 Gray buses checked, zero DRC violations. |
| [Independent OOC](../../results/rev4/ooc/summary.txt) | Four RAMB36s, write 100 MHz and read 125 MHz. 32 to 64 bits FWFT HP1 and 64 to 32 bits Standard HP0. WNS +1.465 ns, WHS +0.069 ns, zero DRC violations. The four CDC-6 warnings concern the four synchronized 11-bit Gray buses. Their max delay and bus skew were checked against 8 ns. Local source registers model launch timing. Check external interfaces in the integrated design. |

The initial route missed hold by 0.105 ns and the build rejected it before bit generation. The final implementation retains related-clock timing checks and adds minimum delay on the first Gray stages and physical hold buffers. Rerun timing for other devices, speed grades and reset sources. Previous benchmark and board results keep their original attribution. See Git history for earlier source versions.

The [ten rebuilt images](../../results/rev4/legacy/implementation.csv) for the original 293 cases have minimum setup slack of +1.590 ns and minimum hold slack of +0.027 ns. Each has zero DRC violations. The fx1 image uses 93 RAMB18s and one RAMB36. The synchronous and asynchronous stimulus controllers hold cycle counters at zero during reset and delay writes until the eighth cycle, removing a combinational busy-to-WE path. The [synchronous top-level check](../measurements/legacy_sync_mux.txt) covers all 56 status words.

## Board checks and limits

Image `46494638` has eight profiles. From high bit to low, the profile number selects asynchronous mode, three synchronizer stages and HP1. Zero selects synchronous mode, two stages and HP0 respectively. Scenarios exercise an S pulse after the first presentation, acceptance during reset, pending flush, full occupancy with head retention, M-only and joint resets, and interleaved clocks under backpressure. Write address 0 to select a profile and address 4 to submit a step. Addresses 8 and 12 return the LUTRAM and BRAM results. Each result has an 11-bit step index above a 21-bit sample containing the valid payload, write count, read count, programmable full and empty flags, S ready and M valid. Invalid payloads are zeroed. Each post-step sample is checked against UVM directly. Reset assertion and release occupy distinct steps. The UVM scoreboard also checks the pre-edge state.

| Independent images | Logical cases | Checked on hardware |
|---|---:|---|
| fs0, fs1, fs2, fs3 | 16, 16, 16, 64 | 100 MHz. A shared status word and joint verdict for each HP0/HP1 pair. |
| ft0, ft1, ft2, ft3 | 20, 18, 18, 56 | Pair status plus separate HP signatures. Edge order preserved at 2.5 MHz write and about 4.167 or 1.786 MHz read. |
| fx1, fx2 | 35, 34 | Original 27 sweep, eight reset and 34 UVM cases. Each instance checks its slot, steps, samples, eight data signatures and one status signature. The combined AXIS test has three instances. |

The ten images cover 293 case IDs. The eight new profiles are separate. Signatures can collide. Gated clocks share a 50 MHz source. UART transport stretches intervals. These runs cover logical edge order and cannot establish original pulse widths, independent-oscillator metastability margins or sustained throughput. UVM classes and coverage execute in the simulator. A hardware pass requires a downloaded image, archived `runs/*/summary.json`, `packets.csv` and a successful packet replay.

## Reproduction

Run at the IP root with ModelSim SE-64 10.5, UVM 1.2, x64 GCC, Icarus, Vivado 2022.2, Python 3.10, psutil, and Yosys or yowasp-yosys. Override the Vivado launcher with `VIVADO_BAT` and the compiler directory with `FIFO_GCC_BIN`. Back up current revision-4 outputs before regenerating them. The compatibility script runs the original regressions in temporary copies and writes to `results/rev4`. Earlier automation uses different source fingerprints. Rebuild any historical bitstream before attributing a result to the present RTL.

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

See the [standalone runner](../STANDALONE.md). After all corresponding images have run, use `python -B demo/rev4/audit.py` to inspect your complete local records offline.
